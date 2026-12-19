import Combine
import FirebaseAuth
import FirebaseFirestore
import Foundation

/// What the app knows about a signed-in user at launch.
struct LaunchProfile: Equatable {
    let user: User
    /// The onboarding screen to resume on, if onboarding was started.
    let onboardingStep: OnboardingStep?
    let onboardingComplete: Bool
}

/// What a signed-in account still lacks before the user can go on.
/// New Google accounts have neither: they get a unique username and a password on "Finish setting up",
/// so they can also sign in with their username or email.
struct AccountSetupNeeds: Equatable {
    var needsUsername: Bool
    var needsPassword: Bool

    static let complete = AccountSetupNeeds(needsUsername: false, needsPassword: false)

    var isComplete: Bool { !needsUsername && !needsPassword }
}

/// Why the launch check failed.
enum LaunchError: Error, Equatable {
    case offline
    case timeout
    case failed(String)

    var userMessage: String {
        switch self {
        case .offline:
            return "You're offline. Check your connection and try again."
        case .timeout:
            return "This is taking longer than usual. Check your connection and try again."
        case .failed:
            return "Something went wrong while loading your account. Please try again."
        }
    }
}

/// Answers the splash screen's questions: is someone signed in, and how far did they get?
protocol LaunchServiceProtocol: AnyObject {
    /// The Firebase Auth user ID, or nil when signed out.
    var signedInUserID: String? { get }

    /// True when the signed-in account was made with Create account and its email isn't verified yet.
    var needsEmailVerification: Bool { get }

    /// Checks whether the account has a username (`accounts/{uid}`) and a password sign-in method.
    func loadAccountSetupNeeds(uid: String) -> AnyPublisher<AccountSetupNeeds, LaunchError>

    /// Loads the user's profile. Emits nil when the user document doesn't exist.
    /// Reads onboarding progress only when `includeOnboarding` is true.
    func loadProfile(uid: String, includeOnboarding: Bool) -> AnyPublisher<LaunchProfile?, LaunchError>
}

/// Reads `users/{uid}` (public profile) and, when asked, `users/{uid}/private/profile` (onboarding progress).
final class FirebaseLaunchService: LaunchServiceProtocol {
    private let db: Firestore

    init(firestore: Firestore = Firestore.firestore()) {
        self.db = firestore
    }

    var signedInUserID: String? {
        Auth.auth().currentUser?.uid
    }

    var needsEmailVerification: Bool {
        FirebaseAuthService.needsEmailVerification(Auth.auth().currentUser)
    }

    func loadAccountSetupNeeds(uid: String) -> AnyPublisher<AccountSetupNeeds, LaunchError> {
        let hasPassword = Auth.auth().currentUser?.providerData
            .contains { $0.providerID == EmailAuthProviderID } ?? false
        let accountRef = db.collection("accounts").document(uid)

        return Future<AccountSetupNeeds, LaunchError> { promise in
            accountRef.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.launchError(from: error)))
                    return
                }
                let hasUsername = snapshot?.exists == true
                promise(.success(AccountSetupNeeds(needsUsername: !hasUsername, needsPassword: !hasPassword)))
            }
        }
        .eraseToAnyPublisher()
    }

    func loadProfile(uid: String, includeOnboarding: Bool) -> AnyPublisher<LaunchProfile?, LaunchError> {
        let userRef = db.collection("users").document(uid)

        return Future<LaunchProfile?, LaunchError> { promise in
            userRef.getDocument { snapshot, error in
                if let error {
                    promise(.failure(Self.launchError(from: error)))
                    return
                }
                guard let snapshot, snapshot.exists, let data = snapshot.data() else {
                    promise(.success(nil))
                    return
                }

                let user = User(
                    id: uid,
                    displayName: data["displayName"] as? String ?? "Member",
                    avatarColorHex: data["avatarColorHex"] as? String ?? User.paletteHexes[0],
                    isOnline: true
                )

                guard includeOnboarding else {
                    promise(.success(LaunchProfile(user: user, onboardingStep: nil, onboardingComplete: false)))
                    return
                }

                userRef.collection("private").document("profile").getDocument { privateSnapshot, privateError in
                    if let privateError {
                        promise(.failure(Self.launchError(from: privateError)))
                        return
                    }
                    let privateData = privateSnapshot?.data() ?? [:]
                    let step = (privateData["onboardingStep"] as? Int).flatMap(OnboardingStep.init(rawValue:))
                    let complete = privateData["onboardingComplete"] as? Bool ?? false
                    promise(.success(LaunchProfile(user: user, onboardingStep: step, onboardingComplete: complete)))
                }
            }
        }
        .eraseToAnyPublisher()
    }

    private static func launchError(from error: Error) -> LaunchError {
        let nsError = error as NSError
        if nsError.domain == FirestoreErrorDomain,
           nsError.code == FirestoreErrorCode.Code.unavailable.rawValue {
            return .offline
        }
        if nsError.domain == NSURLErrorDomain {
            return .offline
        }
        return .failed(error.localizedDescription)
    }
}
