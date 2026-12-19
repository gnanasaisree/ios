import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import GoogleSignIn
import OSLog
import UIKit

private let authLog = Logger(subsystem: "com.pulsechat.app", category: "auth")

/// Why a sign-in step didn't work. `cancelled` is silent; the rest have a message for the user.
enum AuthFlowError: Error, Equatable {
    case cancelled
    case googleNotConfigured
    case invalidUsername
    case usernameTaken
    /// This account already chose a username (the associated value) and it can't be changed.
    case alreadyHasUsername(String)
    case tooManyAttempts
    /// Delete account: the Google account picked to confirm isn't the one signed in.
    case wrongAccount
    case invalidEmail
    case notCampusEmail
    case linkOpenedOnOtherDevice
    case linkExpired
    case offline
    case failed(String)

    var userMessage: String? {
        switch self {
        case .cancelled:
            return nil
        case .googleNotConfigured:
            return "Google sign-in isn't set up yet. Turn on the Google provider in Firebase and download a new GoogleService-Info.plist."
        case .invalidUsername:
            return "Usernames are 3 to 20 characters: lowercase letters, numbers, dots and underscores. They start and end with a letter or number."
        case .usernameTaken:
            return "That username is taken. Try another one."
        case .alreadyHasUsername(let username):
            return "Your username is already set to \(username). Tap Continue to keep going."
        case .tooManyAttempts:
            return "Too many attempts. Wait a moment and try again."
        case .wrongAccount:
            return "That's a different Google account. Choose the one you use with Pulsechat."
        case .invalidEmail:
            return "That doesn't look like an email address."
        case .notCampusEmail:
            return "That email isn't from a campus we support yet."
        case .linkOpenedOnOtherDevice:
            return "Open the sign-in link on the same phone you requested it from."
        case .linkExpired:
            return "That link has expired or was already used. Request a new one."
        case .offline:
            return "You're offline. Check your connection and try again."
        case .failed(let detail):
            #if DEBUG
            return "Something went wrong: \(detail)"
            #else
            return "Something went wrong. Please try again."
            #endif
        }
    }
}

/// Sign-in (S1) is Google only. Right after it, the user claims a unique username, which is their only
/// and public name (shown everywhere instead of a real name).
protocol AuthServiceProtocol: AnyObject {
    /// The Firebase user ID: the current value first, then every change (nil when signed out).
    var userIDPublisher: AnyPublisher<String?, Never> { get }

    /// Errors from work that finishes outside the sign-in screen, such as opening an email link.
    var linkSignInErrorPublisher: AnyPublisher<AuthFlowError, Never> { get }

    /// The signed-in account's display name. Set to the username once one is claimed.
    var currentUserDisplayName: String? { get }

    /// The campus email a link was last sent to, if it hasn't been used yet.
    var pendingCampusEmail: String? { get }

    func signInWithGoogle() -> AnyPublisher<Void, AuthFlowError>

    /// Emits whether a username is free. The username must already be valid.
    /// Reserved names (such as "admin") are never free.
    func isUsernameAvailable(_ username: String) -> AnyPublisher<Bool, AuthFlowError>

    /// Claims the username for the signed-in account, once, and makes it the account's public name.
    /// Claiming the name the account already has succeeds again, so retrying is safe.
    func claimUsername(_ username: String) -> AnyPublisher<Void, AuthFlowError>

    /// Campus email link: kept for verifying a campus later. Nothing in the UI sends it yet.
    func sendCampusSignInLink(to email: String) -> AnyPublisher<Void, AuthFlowError>

    /// Handles a URL opened by the app. Returns true when it belonged to sign-in
    /// (the Google redirect or a campus email link).
    @discardableResult
    func handleOpenURL(_ url: URL) -> Bool

    func signOut()

    /// Delete account, step 1: Firebase only deletes an account after a recent sign-in,
    /// so the user confirms with the same Google account first.
    func reauthenticateWithGoogle() -> AnyPublisher<Void, AuthFlowError>

    /// Delete account, last step: removes the Firebase account. Delete its data before this.
    func deleteAccount() -> AnyPublisher<Void, AuthFlowError>
}

final class FirebaseAuthService: AuthServiceProtocol {
    private static let pendingEmailKey = "pulsechat.pendingCampusEmail"
    private static let usernameTakenCode = 409
    private static let alreadyHasUsernameCode = 410
    private static let existingUsernameKey = "existingUsername"

    /// Names nobody can claim. Keep in step with `reservedUsernames()` in `firestore.rules`.
    static let reservedUsernames: Set<String> = [
        "admin", "administrator", "support", "help", "moderator", "mod", "staff", "team",
        "pulsechat", "pulse", "official", "system", "root", "null", "undefined",
        "me", "you", "everyone", "anonymous", "deleted", "unknown", "test"
    ]

    private let db: Firestore
    private let defaults: UserDefaults
    private let userIDSubject: CurrentValueSubject<String?, Never>
    private let linkErrorSubject = PassthroughSubject<AuthFlowError, Never>()
    private var authStateHandle: AuthStateDidChangeListenerHandle?

    init(firestore: Firestore = Firestore.firestore(), defaults: UserDefaults = .standard) {
        self.db = firestore
        self.defaults = defaults
        self.userIDSubject = CurrentValueSubject(Auth.auth().currentUser?.uid)
        authStateHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            self?.userIDSubject.send(user?.uid)
        }
    }

    deinit {
        if let authStateHandle {
            Auth.auth().removeStateDidChangeListener(authStateHandle)
        }
    }

    var userIDPublisher: AnyPublisher<String?, Never> {
        userIDSubject
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    var linkSignInErrorPublisher: AnyPublisher<AuthFlowError, Never> {
        linkErrorSubject
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    var currentUserDisplayName: String? {
        Auth.auth().currentUser?.displayName
    }

    private(set) var pendingCampusEmail: String? {
        get { defaults.string(forKey: Self.pendingEmailKey) }
        set { defaults.set(newValue, forKey: Self.pendingEmailKey) }
    }

    // MARK: - Google

    func signInWithGoogle() -> AnyPublisher<Void, AuthFlowError> {
        googleCredential()
            .flatMap { credential in
                Future<Void, AuthFlowError> { promise in
                    Auth.auth().signIn(with: credential) { result, error in
                        if let error {
                            promise(.failure(Self.authError(from: error)))
                        } else {
                            authLog.info("Google sign-in complete, uid \(result?.user.uid ?? "nil", privacy: .private)")
                            promise(.success(()))
                        }
                    }
                }
            }
            .eraseToAnyPublisher()
    }

    func reauthenticateWithGoogle() -> AnyPublisher<Void, AuthFlowError> {
        guard let user = Auth.auth().currentUser else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        return googleCredential()
            .flatMap { credential in
                Future<Void, AuthFlowError> { promise in
                    user.reauthenticate(with: credential) { _, error in
                        if let error {
                            promise(.failure(Self.authError(from: error)))
                        } else {
                            promise(.success(()))
                        }
                    }
                }
            }
            .eraseToAnyPublisher()
    }

    func deleteAccount() -> AnyPublisher<Void, AuthFlowError> {
        guard let user = Auth.auth().currentUser else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        return Future<Void, AuthFlowError> { promise in
            user.delete { error in
                if let error {
                    promise(.failure(Self.authError(from: error)))
                } else {
                    GIDSignIn.sharedInstance.signOut()
                    promise(.success(()))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    /// Shows Google sign-in and turns its result into a Firebase credential.
    private func googleCredential() -> AnyPublisher<AuthCredential, AuthFlowError> {
        Future<AuthCredential, AuthFlowError> { promise in
            DispatchQueue.main.async {
                guard let clientID = FirebaseApp.app()?.options.clientID else {
                    promise(.failure(.googleNotConfigured))
                    return
                }
                guard let presenter = Self.topViewController() else {
                    promise(.failure(.failed("No window to present Google sign-in from.")))
                    return
                }

                GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
                GIDSignIn.sharedInstance.signIn(withPresenting: presenter) { result, error in
                    if let error {
                        promise(.failure(Self.googleError(from: error)))
                        return
                    }
                    guard let user = result?.user, let idToken = user.idToken?.tokenString else {
                        promise(.failure(.failed("Google didn't return an ID token.")))
                        return
                    }
                    promise(.success(GoogleAuthProvider.credential(
                        withIDToken: idToken,
                        accessToken: user.accessToken.tokenString
                    )))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    // MARK: - Username

    func isUsernameAvailable(_ username: String) -> AnyPublisher<Bool, AuthFlowError> {
        let username = Self.normalizedUsername(username)
        guard Self.isValidUsername(username) else {
            return Fail(error: .invalidUsername).eraseToAnyPublisher()
        }
        if Self.reservedUsernames.contains(username) {
            return Just(false).setFailureType(to: AuthFlowError.self).eraseToAnyPublisher()
        }
        let uid = Auth.auth().currentUser?.uid
        let ref = db.collection("usernames").document(username)
        return Future<Bool, AuthFlowError> { promise in
            ref.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.firestoreError(from: error)))
                    return
                }
                guard let snapshot, snapshot.exists else {
                    promise(.success(true))
                    return
                }
                // Free if it's already this account's own name.
                promise(.success(uid != nil && snapshot.data()?["uid"] as? String == uid))
            }
        }
        .eraseToAnyPublisher()
    }

    func claimUsername(_ username: String) -> AnyPublisher<Void, AuthFlowError> {
        let username = Self.normalizedUsername(username)
        guard Self.isValidUsername(username) else {
            return Fail(error: .invalidUsername).eraseToAnyPublisher()
        }
        guard !Self.reservedUsernames.contains(username) else {
            return Fail(error: .usernameTaken).eraseToAnyPublisher()
        }
        guard let user = Auth.auth().currentUser else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }

        let db = self.db
        return Future<Void, AuthFlowError> { promise in
            Self.claimUsername(username, uid: user.uid, in: db) { error in
                if let error {
                    promise(.failure(error))
                    return
                }
                let change = user.createProfileChangeRequest()
                change.displayName = username
                change.commitChanges { error in
                    if let error {
                        authLog.error("Couldn't set the display name: \(error.localizedDescription, privacy: .public)")
                    }
                }
                promise(.success(()))
            }
        }
        .eraseToAnyPublisher()
    }

    /// In one transaction:
    /// - `usernames/{username}` → { uid, createdAt }: keeps usernames unique. Holds no email.
    /// - `accounts/{uid}` → { username, createdAt }: one username per account, readable only by its owner.
    /// - `users/{uid}` (public profile) gets `username`, and `displayName` = username for the chat screens.
    /// The rules allow each `usernames` and `accounts` document to be created once.
    static func claimUsername(
        _ username: String,
        uid: String,
        in db: Firestore,
        completion: @escaping (AuthFlowError?) -> Void
    ) {
        let usernameRef = db.collection("usernames").document(username)
        let accountRef = db.collection("accounts").document(uid)
        let userRef = db.collection("users").document(uid)

        db.runTransaction({ transaction, errorPointer -> Any? in
            let usernameSnapshot: DocumentSnapshot
            let accountSnapshot: DocumentSnapshot
            let userSnapshot: DocumentSnapshot
            do {
                usernameSnapshot = try transaction.getDocument(usernameRef)
                accountSnapshot = try transaction.getDocument(accountRef)
                userSnapshot = try transaction.getDocument(userRef)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }

            if let existing = accountSnapshot.data()?["username"] as? String, existing != username {
                errorPointer?.pointee = NSError(
                    domain: "PulseChat",
                    code: Self.alreadyHasUsernameCode,
                    userInfo: [Self.existingUsernameKey: existing]
                )
                return nil
            }
            if usernameSnapshot.exists, usernameSnapshot.data()?["uid"] as? String != uid {
                errorPointer?.pointee = NSError(domain: "PulseChat", code: Self.usernameTakenCode)
                return nil
            }

            if !usernameSnapshot.exists {
                transaction.setData([
                    "uid": uid,
                    "createdAt": FieldValue.serverTimestamp()
                ], forDocument: usernameRef)
            }
            if !accountSnapshot.exists {
                transaction.setData([
                    "username": username,
                    "createdAt": FieldValue.serverTimestamp()
                ], forDocument: accountRef)
            }

            var publicProfile: [String: Any] = [
                "username": username,
                "displayName": username
            ]
            if userSnapshot.data()?["avatarColorHex"] == nil {
                publicProfile["avatarColorHex"] = User.paletteHexes.randomElement() ?? User.paletteHexes[0]
            }
            transaction.setData(publicProfile, forDocument: userRef, merge: true)
            return nil
        }) { _, error in
            guard let error else {
                completion(nil)
                return
            }
            let nsError = error as NSError
            if nsError.domain == "PulseChat" && nsError.code == Self.usernameTakenCode {
                completion(.usernameTaken)
            } else if nsError.domain == "PulseChat" && nsError.code == Self.alreadyHasUsernameCode {
                completion(.alreadyHasUsername(nsError.userInfo[Self.existingUsernameKey] as? String ?? ""))
            } else {
                completion(Self.firestoreError(from: error))
            }
        }
    }

    // MARK: - Campus email link

    func sendCampusSignInLink(to email: String) -> AnyPublisher<Void, AuthFlowError> {
        let normalized = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let domain = Self.emailDomain(of: normalized) else {
            return Fail(error: .invalidEmail).eraseToAnyPublisher()
        }

        let candidates = Self.campusDomainCandidates(for: domain)
        let db = self.db

        return Future<Void, AuthFlowError> { [weak self] promise in
            // The email must belong to a listed campus: campuses/{domain}, or a parent domain of it.
            db.collection("campuses")
                .whereField(FieldPath.documentID(), in: candidates)
                .limit(to: 1)
                .getDocuments { snapshot, error in
                    if let error {
                        promise(.failure(Self.firestoreError(from: error)))
                        return
                    }
                    guard snapshot?.documents.isEmpty == false else {
                        promise(.failure(.notCampusEmail))
                        return
                    }
                    guard let settings = Self.actionCodeSettings() else {
                        promise(.failure(.failed("Missing Firebase project ID.")))
                        return
                    }

                    Auth.auth().sendSignInLink(toEmail: normalized, actionCodeSettings: settings) { error in
                        if let error {
                            promise(.failure(Self.authError(from: error)))
                            return
                        }
                        self?.pendingCampusEmail = normalized
                        promise(.success(()))
                    }
                }
        }
        .eraseToAnyPublisher()
    }

    // MARK: - URLs

    @discardableResult
    func handleOpenURL(_ url: URL) -> Bool {
        if GIDSignIn.sharedInstance.handle(url) {
            return true
        }

        // Campus email links (dormant). Before turning campus verification on, this must link the
        // campus email to the signed-in account instead of signing in to a separate one (BUGS.md, BUG-18).
        let link = url.absoluteString
        guard Auth.auth().isSignIn(withEmailLink: link) else {
            return false
        }
        guard let email = pendingCampusEmail else {
            linkErrorSubject.send(.linkOpenedOnOtherDevice)
            return true
        }

        Auth.auth().signIn(withEmail: email, link: link) { [weak self] _, error in
            if let error {
                self?.linkErrorSubject.send(Self.authError(from: error))
                return
            }
            self?.pendingCampusEmail = nil
        }
        return true
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        try? Auth.auth().signOut()
    }

    // MARK: - Helpers

    /// "  Sam_99 " → "sam_99"
    static func normalizedUsername(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 3 to 20 characters: lowercase letters, numbers, dots and underscores.
    /// Starts and ends with a letter or number, and has no ".." in it.
    /// Keep in step with `isValidUsername()` in `firestore.rules`.
    static func isValidUsername(_ username: String) -> Bool {
        username.range(of: "^[a-z0-9][a-z0-9_.]{1,18}[a-z0-9]$", options: .regularExpression) != nil
            && !username.contains("..")
    }

    /// "name@cs.uni.edu" → "cs.uni.edu". Nil if the address isn't shaped like an email.
    static func emailDomain(of email: String) -> String? {
        let parts = email.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."),
              !parts[1].hasPrefix("."), !parts[1].hasSuffix("."),
              !email.contains(" ") else {
            return nil
        }
        return String(parts[1])
    }

    /// "cs.uni.edu" → ["cs.uni.edu", "uni.edu"]: the domain and its parents, down to two labels.
    static func campusDomainCandidates(for domain: String) -> [String] {
        let labels = domain.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return [domain] }
        return (0...(labels.count - 2)).map { labels[$0...].joined(separator: ".") }
    }

    /// The link opens https://<project>.firebaseapp.com/finishSignIn, which iOS hands to the app
    /// as a universal link (needs the Associated Domains entitlement, currently off).
    private static func actionCodeSettings() -> ActionCodeSettings? {
        guard let projectID = FirebaseApp.app()?.options.projectID,
              let url = URL(string: "https://\(projectID).firebaseapp.com/finishSignIn") else {
            return nil
        }
        let settings = ActionCodeSettings()
        settings.url = url
        settings.handleCodeInApp = true
        settings.linkDomain = "\(projectID).firebaseapp.com"
        if let bundleID = Bundle.main.bundleIdentifier {
            settings.setIOSBundleID(bundleID)
        }
        return settings
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }

    private static func googleError(from error: Error) -> AuthFlowError {
        let nsError = error as NSError
        authLog.error("Google sign-in failed: \(nsError.domain, privacy: .public) \(nsError.code) \(error.localizedDescription, privacy: .public)")
        if let gidError = error as? GIDSignInError, gidError.code == .canceled {
            return .cancelled
        }
        if nsError.domain == NSURLErrorDomain {
            return .offline
        }
        return .failed(error.localizedDescription)
    }

    private static func authError(from error: Error) -> AuthFlowError {
        let nsError = error as NSError
        authLog.error("Firebase Auth failed: \(nsError.domain, privacy: .public) \(nsError.code) \(error.localizedDescription, privacy: .public)")
        guard nsError.domain == "FIRAuthErrorDomain", let code = AuthErrorCode(rawValue: nsError.code) else {
            return nsError.domain == NSURLErrorDomain ? .offline : .failed(error.localizedDescription)
        }
        switch code {
        case .networkError:
            return .offline
        case .invalidEmail:
            return .invalidEmail
        case .tooManyRequests:
            return .tooManyAttempts
        case .userMismatch:
            return .wrongAccount
        case .expiredActionCode, .invalidActionCode:
            return .linkExpired
        default:
            return .failed(error.localizedDescription)
        }
    }

    private static func firestoreError(from error: Error) -> AuthFlowError {
        let nsError = error as NSError
        authLog.error("Firestore failed: \(nsError.domain, privacy: .public) \(nsError.code) \(error.localizedDescription, privacy: .public)")
        if nsError.domain == FirestoreErrorDomain,
           nsError.code == FirestoreErrorCode.Code.unavailable.rawValue {
            return .offline
        }
        return .failed(error.localizedDescription)
    }
}
