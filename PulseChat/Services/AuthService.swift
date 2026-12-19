import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import GoogleSignIn
import OSLog
import UIKit

private let authLog = Logger(subsystem: "com.pulsechat.app", category: "auth")

/// Why a sign-in attempt didn't work. `cancelled` is silent; the rest have a message for the user.
enum AuthFlowError: Error, Equatable {
    case cancelled
    case googleNotConfigured
    case wrongCredentials
    case invalidEmail
    case invalidUsername
    case usernameTaken
    case emailInUse
    case weakPassword
    case passwordsDontMatch
    case alreadyHasUsername
    case signInAgainToSetPassword
    case tooManyAttempts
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
        case .wrongCredentials:
            return "Wrong username, email or password."
        case .invalidEmail:
            return "That doesn't look like an email address."
        case .invalidUsername:
            return "Usernames are 3 to 20 characters: lowercase letters, numbers, dots and underscores."
        case .usernameTaken:
            return "That username is taken. Try another one."
        case .emailInUse:
            return "There's already an account with that email. Sign in with Google or your password instead, or use Forgot password."
        case .alreadyHasUsername:
            return "This account already has a username."
        case .signInAgainToSetPassword:
            return "For your security, sign in with Google again, then set your password."
        case .weakPassword:
            return "Use a password with at least \(FirebaseAuthService.minimumPasswordLength) characters."
        case .passwordsDontMatch:
            return "The passwords don't match."
        case .tooManyAttempts:
            return "Too many attempts. Wait a moment and try again."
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

/// Signs the user in (S1): Google, or email/username with a password. Also creates accounts and resets passwords.
protocol AuthServiceProtocol: AnyObject {
    /// The Firebase user ID: the current value first, then every change (nil when signed out).
    var userIDPublisher: AnyPublisher<String?, Never> { get }

    /// Errors from work that finishes outside the sign-in screen, such as opening an email link.
    var linkSignInErrorPublisher: AnyPublisher<AuthFlowError, Never> { get }

    /// The signed-in user's display name (their username or Google name), used to prefill the profile.
    var currentUserDisplayName: String? { get }

    /// The campus email a link was last sent to, if it hasn't been used yet.
    var pendingCampusEmail: String? { get }

    /// Returns, once, an error that happened after the sign-in screen was replaced
    /// (for example, account creation that had to be undone).
    func takePendingError() -> AuthFlowError?

    func signInWithGoogle() -> AnyPublisher<Void, AuthFlowError>

    /// Signs in with an email address or a username, and a password.
    func signIn(identifier: String, password: String) -> AnyPublisher<Void, AuthFlowError>

    /// Emits whether a username is free. The username must already be valid.
    func isUsernameAvailable(_ username: String) -> AnyPublisher<Bool, AuthFlowError>

    /// Creates an email/password account and reserves its username.
    func createAccount(username: String, email: String, password: String) -> AnyPublisher<Void, AuthFlowError>

    /// True when the signed-in account was made with Create account (email + password)
    /// and its email isn't verified yet. Google accounts never need this: Google has verified the email.
    var needsEmailVerification: Bool { get }

    /// The signed-in account's email, shown on the "Verify your email" screen.
    var currentUserEmail: String? { get }

    /// Sends the verification email again.
    func sendEmailVerification() -> AnyPublisher<Void, AuthFlowError>

    /// Asks Firebase for the latest account state and emits whether the email is verified now.
    func refreshEmailVerified() -> AnyPublisher<Bool, AuthFlowError>

    /// Finishes an account that is missing a username or a password (a new Google account):
    /// claims the username for this account, and adds the password so the user can also
    /// sign in with their username or email. Pass nil for whatever the account already has.
    func completeAccountSetup(username: String?, password: String?) -> AnyPublisher<Void, AuthFlowError>

    /// Sends a password-reset email. Accepts an email or a username.
    /// Succeeds even when no account matches, so it can't be used to find out who has an account.
    func sendPasswordReset(identifier: String) -> AnyPublisher<Void, AuthFlowError>

    /// Campus email link: kept for verifying a campus later (S2).
    func sendCampusSignInLink(to email: String) -> AnyPublisher<Void, AuthFlowError>

    /// Handles a URL opened by the app. Returns true when it belonged to sign-in
    /// (the Google redirect or a campus email link).
    @discardableResult
    func handleOpenURL(_ url: URL) -> Bool

    func signOut()
}

final class FirebaseAuthService: AuthServiceProtocol {
    static let minimumPasswordLength = 8
    private static let pendingEmailKey = "pulsechat.pendingCampusEmail"
    private static let usernameTakenCode = 409
    private static let alreadyHasUsernameCode = 410

    private let db: Firestore
    private let defaults: UserDefaults
    private let userIDSubject: CurrentValueSubject<String?, Never>
    private let linkErrorSubject = PassthroughSubject<AuthFlowError, Never>()
    private var authStateHandle: AuthStateDidChangeListenerHandle?
    private var pendingError: AuthFlowError?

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

    func takePendingError() -> AuthFlowError? {
        defer { pendingError = nil }
        return pendingError
    }

    // MARK: - Google

    func signInWithGoogle() -> AnyPublisher<Void, AuthFlowError> {
        Future<Void, AuthFlowError> { promise in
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

                    let credential = GoogleAuthProvider.credential(
                        withIDToken: idToken,
                        accessToken: user.accessToken.tokenString
                    )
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
        }
        .eraseToAnyPublisher()
    }

    // MARK: - Email verification

    var needsEmailVerification: Bool {
        Self.needsEmailVerification(Auth.auth().currentUser)
    }

    var currentUserEmail: String? {
        Auth.auth().currentUser?.email
    }

    /// Only email/password accounts are checked. An account that also has Google linked counts as verified.
    static func needsEmailVerification(_ user: FirebaseAuth.User?) -> Bool {
        guard let user, !user.isEmailVerified else { return false }
        let providers = Set(user.providerData.map(\.providerID))
        return providers.contains(EmailAuthProviderID) && !providers.contains(GoogleAuthProviderID)
    }

    func sendEmailVerification() -> AnyPublisher<Void, AuthFlowError> {
        Future<Void, AuthFlowError> { promise in
            guard let user = Auth.auth().currentUser else {
                promise(.failure(.failed("Not signed in.")))
                return
            }
            user.sendEmailVerification { error in
                if let error {
                    promise(.failure(Self.authError(from: error)))
                } else {
                    promise(.success(()))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func refreshEmailVerified() -> AnyPublisher<Bool, AuthFlowError> {
        Future<Bool, AuthFlowError> { promise in
            guard let user = Auth.auth().currentUser else {
                promise(.failure(.failed("Not signed in.")))
                return
            }
            user.reload { error in
                if let error {
                    promise(.failure(Self.authError(from: error)))
                    return
                }
                // Refresh the ID token too, so Firestore rules see email_verified = true straight away.
                guard let refreshed = Auth.auth().currentUser else {
                    promise(.failure(.failed("Not signed in.")))
                    return
                }
                refreshed.getIDTokenForcingRefresh(true) { _, _ in
                    promise(.success(!Self.needsEmailVerification(refreshed)))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    // MARK: - Email or username + password

    func signIn(identifier: String, password: String) -> AnyPublisher<Void, AuthFlowError> {
        resolveEmail(for: identifier)
            .flatMap { email -> AnyPublisher<Void, AuthFlowError> in
                guard let email else {
                    return Fail(error: .wrongCredentials).eraseToAnyPublisher()
                }
                return Future<Void, AuthFlowError> { promise in
                    Auth.auth().signIn(withEmail: email, password: password) { _, error in
                        if let error {
                            promise(.failure(Self.authError(from: error)))
                        } else {
                            promise(.success(()))
                        }
                    }
                }
                .eraseToAnyPublisher()
            }
            .eraseToAnyPublisher()
    }

    func isUsernameAvailable(_ username: String) -> AnyPublisher<Bool, AuthFlowError> {
        let username = Self.normalizedUsername(username)
        guard Self.isValidUsername(username) else {
            return Fail(error: .invalidUsername).eraseToAnyPublisher()
        }
        let ref = db.collection("usernames").document(username)
        return Future<Bool, AuthFlowError> { promise in
            ref.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.firestoreError(from: error)))
                } else {
                    promise(.success(snapshot?.exists != true))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    func createAccount(username: String, email: String, password: String) -> AnyPublisher<Void, AuthFlowError> {
        let username = Self.normalizedUsername(username)
        let email = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard Self.isValidUsername(username) else {
            return Fail(error: .invalidUsername).eraseToAnyPublisher()
        }
        guard Self.emailDomain(of: email) != nil else {
            return Fail(error: .invalidEmail).eraseToAnyPublisher()
        }
        guard password.count >= Self.minimumPasswordLength else {
            return Fail(error: .weakPassword).eraseToAnyPublisher()
        }

        return isUsernameAvailable(username)
            .flatMap { [weak self] isAvailable -> AnyPublisher<Void, AuthFlowError> in
                guard isAvailable else {
                    return Fail(error: .usernameTaken).eraseToAnyPublisher()
                }
                guard let self else {
                    return Fail(error: .cancelled).eraseToAnyPublisher()
                }
                return self.createUserAndReserveUsername(username: username, email: email, password: password)
            }
            .eraseToAnyPublisher()
    }

    func sendPasswordReset(identifier: String) -> AnyPublisher<Void, AuthFlowError> {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("@") && Self.emailDomain(of: trimmed.lowercased()) == nil {
            return Fail(error: .invalidEmail).eraseToAnyPublisher()
        }

        return resolveEmail(for: trimmed)
            .flatMap { email -> AnyPublisher<Void, AuthFlowError> in
                guard let email else {
                    // Unknown username: report success anyway.
                    return Just(()).setFailureType(to: AuthFlowError.self).eraseToAnyPublisher()
                }
                return Future<Void, AuthFlowError> { promise in
                    Auth.auth().sendPasswordReset(withEmail: email) { error in
                        guard let error else {
                            promise(.success(()))
                            return
                        }
                        let flowError = Self.authError(from: error)
                        // Unknown email: report success anyway.
                        promise(flowError == .wrongCredentials ? .success(()) : .failure(flowError))
                    }
                }
                .eraseToAnyPublisher()
            }
            .eraseToAnyPublisher()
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
    static func isValidUsername(_ username: String) -> Bool {
        username.range(of: "^[a-z0-9_.]{3,20}$", options: .regularExpression) != nil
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

    /// An email is used as is. A username is looked up in `usernames/{username}`.
    /// Emits nil when no account matches (the caller decides what that means).
    private func resolveEmail(for identifier: String) -> AnyPublisher<String?, AuthFlowError> {
        let trimmed = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("@") {
            return Just(trimmed.lowercased())
                .setFailureType(to: AuthFlowError.self)
                .eraseToAnyPublisher()
        }

        let username = Self.normalizedUsername(trimmed)
        guard Self.isValidUsername(username) else {
            return Just(nil).setFailureType(to: AuthFlowError.self).eraseToAnyPublisher()
        }

        let ref = db.collection("usernames").document(username)
        return Future<String?, AuthFlowError> { promise in
            ref.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.firestoreError(from: error)))
                } else {
                    promise(.success(snapshot?.data()?["email"] as? String))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    /// Creates the Firebase account, then claims `usernames/{username}` in a transaction.
    /// If the username was taken in the meantime, the new account is deleted again.
    private func createUserAndReserveUsername(
        username: String,
        email: String,
        password: String
    ) -> AnyPublisher<Void, AuthFlowError> {
        let db = self.db

        return Future<Void, AuthFlowError> { [weak self] promise in
            Auth.auth().createUser(withEmail: email, password: password) { result, error in
                if let error {
                    promise(.failure(Self.authError(from: error)))
                    return
                }
                guard let user = result?.user else {
                    promise(.failure(.failed("Firebase didn't return the new account.")))
                    return
                }

                let changeRequest = user.createProfileChangeRequest()
                changeRequest.displayName = username
                changeRequest.commitChanges(completion: nil)

                Self.claimUsername(username, uid: user.uid, email: email, in: db) { flowError in
                    guard let flowError else {
                        user.sendEmailVerification(completion: nil)
                        promise(.success(()))
                        return
                    }
                    // Undo: the app has signed in already, so the sign-in screen may be gone; keep the error for it.
                    self?.pendingError = flowError
                    user.delete(completion: nil)
                    promise(.failure(flowError))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    /// Claims `usernames/{username}` for an account and records it in `accounts/{uid}`, in one transaction.
    /// One username per account and one account per username: the rules allow each document to be created once.
    /// An account that reserved the name earlier (before `accounts` existed) can claim it again.
    static func claimUsername(
        _ username: String,
        uid: String,
        email: String,
        in db: Firestore,
        completion: @escaping (AuthFlowError?) -> Void
    ) {
        let usernameRef = db.collection("usernames").document(username)
        let accountRef = db.collection("accounts").document(uid)

        db.runTransaction({ transaction, errorPointer -> Any? in
            let usernameSnapshot: DocumentSnapshot
            let accountSnapshot: DocumentSnapshot
            do {
                usernameSnapshot = try transaction.getDocument(usernameRef)
                accountSnapshot = try transaction.getDocument(accountRef)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }

            if accountSnapshot.exists {
                errorPointer?.pointee = NSError(domain: "PulseChat", code: Self.alreadyHasUsernameCode)
                return nil
            }
            if usernameSnapshot.exists, usernameSnapshot.data()?["uid"] as? String != uid {
                errorPointer?.pointee = NSError(domain: "PulseChat", code: Self.usernameTakenCode)
                return nil
            }

            if !usernameSnapshot.exists {
                transaction.setData([
                    "uid": uid,
                    "email": email,
                    "createdAt": FieldValue.serverTimestamp()
                ], forDocument: usernameRef)
            }
            transaction.setData([
                "username": username,
                "createdAt": FieldValue.serverTimestamp()
            ], forDocument: accountRef)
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
                completion(.alreadyHasUsername)
            } else {
                completion(Self.firestoreError(from: error))
            }
        }
    }

    // MARK: - Finish account setup (new Google accounts)

    func completeAccountSetup(username: String?, password: String?) -> AnyPublisher<Void, AuthFlowError> {
        guard let user = Auth.auth().currentUser, let email = user.email else {
            return Fail(error: .failed("Not signed in.")).eraseToAnyPublisher()
        }
        if let password, password.count < Self.minimumPasswordLength {
            return Fail(error: .weakPassword).eraseToAnyPublisher()
        }

        let db = self.db
        let normalized = username.map(Self.normalizedUsername)
        if let normalized, !Self.isValidUsername(normalized) {
            return Fail(error: .invalidUsername).eraseToAnyPublisher()
        }

        // 1. The username first: if it's taken, nothing else changes.
        let claim: AnyPublisher<Void, AuthFlowError>
        if let normalized {
            claim = Future<Void, AuthFlowError> { promise in
                Self.claimUsername(normalized, uid: user.uid, email: email, in: db) { error in
                    if error == .alreadyHasUsername {
                        // Saved on an earlier try whose password step failed: go on to the password.
                        promise(.success(()))
                    } else if let error {
                        promise(.failure(error))
                    } else {
                        let change = user.createProfileChangeRequest()
                        change.displayName = normalized
                        change.commitChanges(completion: nil)
                        promise(.success(()))
                    }
                }
            }
            .eraseToAnyPublisher()
        } else {
            claim = Just(()).setFailureType(to: AuthFlowError.self).eraseToAnyPublisher()
        }

        // 2. Then the password, added to the same account as an email/password sign-in method.
        return claim
            .flatMap { _ -> AnyPublisher<Void, AuthFlowError> in
                guard let password else {
                    return Just(()).setFailureType(to: AuthFlowError.self).eraseToAnyPublisher()
                }
                return Future<Void, AuthFlowError> { promise in
                    let credential = EmailAuthProvider.credential(withEmail: email, password: password)
                    user.link(with: credential) { _, error in
                        guard let error else {
                            promise(.success(()))
                            return
                        }
                        let nsError = error as NSError
                        if nsError.domain == "FIRAuthErrorDomain",
                           AuthErrorCode(rawValue: nsError.code) == .providerAlreadyLinked {
                            promise(.success(()))
                        } else {
                            promise(.failure(Self.authError(from: error)))
                        }
                    }
                }
                .eraseToAnyPublisher()
            }
            .eraseToAnyPublisher()
    }

    /// The link opens https://<project>.firebaseapp.com/finishSignIn, which iOS hands to the app
    /// as a universal link (see the Associated Domains entitlement).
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
        case .wrongPassword, .userNotFound, .invalidCredential:
            return .wrongCredentials
        case .emailAlreadyInUse, .credentialAlreadyInUse:
            return .emailInUse
        case .requiresRecentLogin:
            return .signInAgainToSetPassword
        case .weakPassword:
            return .weakPassword
        case .tooManyRequests:
            return .tooManyAttempts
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
