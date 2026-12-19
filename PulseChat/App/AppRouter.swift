import Combine
import Foundation

/// The three onboarding screens (S2, S3, S3b). Raw values match `onboardingStep` in Firestore.
enum OnboardingStep: Int, Codable, CaseIterable {
    case identity = 1
    case interests = 2
    case location = 3

    /// The step Back goes to, or nil on the first step.
    var previous: OnboardingStep? {
        OnboardingStep(rawValue: rawValue - 1)
    }

    var title: String {
        switch self {
        case .identity: return "Your identity"
        case .interests: return "Interests and icebreaker"
        case .location: return "Location"
        }
    }
}

/// Top-level screens of the app.
enum AppRoute: Equatable {
    case splash
    /// S1: Google, or email/username and password.
    case signIn
    /// After Create account: wait until the email is verified, then onboarding.
    case verifyEmail
    /// A new Google account picks a unique username and a password.
    case accountSetup(AccountSetupNeeds)
    /// Signed in with Firebase but no profile yet, while onboarding is switched off:
    /// the old nickname screen (`LoginView`) creates the profile for now.
    case profileSetup
    case onboarding(OnboardingStep)
    case main
}

/// Decides which top-level screen is shown. Starts on the splash, then follows Firebase Auth and the chat session:
/// signing in on S1 re-runs the launch check, connecting the chat session shows the main screen,
/// and any later sign-out goes back to S1.
final class AppRouter: ObservableObject {
    @Published private(set) var route: AppRoute = .splash
    /// Set by "Skip to the app for now" on onboarding screens that aren't built yet. Lasts until sign-out.
    @Published private(set) var isSkippingOnboarding = false

    private let session: SessionViewModel
    private let authService: AuthServiceProtocol?
    private var cancellables = Set<AnyCancellable>()

    init(session: SessionViewModel, authService: AuthServiceProtocol? = nil) {
        self.session = session
        self.authService = authService

        session.$currentUser
            .map { $0 != nil }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] isSignedIn in
                self?.sessionChanged(isSignedIn: isSignedIn)
            }
            .store(in: &cancellables)

        // If restoring a saved session at launch fails, fall back to sign-in.
        session.$authErrorMessage
            .compactMap { $0 }
            .sink { [weak self] _ in
                guard let self, self.route == .splash else { return }
                self.route = .signIn
            }
            .store(in: &cancellables)

        authService?.userIDPublisher
            .sink { [weak self] userID in
                self?.authUserChanged(userID: userID)
            }
            .store(in: &cancellables)
    }

    /// Called by the splash screen once it knows where the user should go.
    func finishLaunch(_ destination: SplashDestination) {
        switch destination {
        case .signIn:
            route = .signIn
        case .verifyEmail:
            route = .verifyEmail
        case .accountSetup(let needs):
            route = .accountSetup(needs)
        case .profileSetup:
            // Start from the username (or Google name) the account was created with.
            if session.nicknameInput.isEmpty, let name = authService?.currentUserDisplayName {
                session.nicknameInput = name
            }
            route = .profileSetup
        case .onboarding(let step):
            route = .onboarding(step)
        case .main(let user):
            // Stay on the splash until the chat session is connected; `sessionChanged` then shows main.
            session.restoreSession(as: user)
        }
    }

    /// Sign-in on S1 succeeded: run the launch check again to pick the next screen.
    /// Doesn't wait for `userIDPublisher`, which drops a user ID it has already sent
    /// (for example when Firebase still held the same account), and would leave S1 on screen.
    func signInSucceeded() {
        if route == .signIn {
            route = .splash
        }
    }

    /// The email is verified: run the launch check again to continue to onboarding.
    func emailVerified() {
        if route == .verifyEmail {
            route = .splash
        }
    }

    /// The username and password are saved: run the launch check again to continue.
    func accountSetupFinished() {
        if case .accountSetup = route {
            route = .splash
        }
    }

    /// S2 saved: on to the next onboarding step.
    func identitySaved() {
        if route == .onboarding(.identity) {
            route = .onboarding(.interests)
        }
    }

    /// Back on an onboarding step: the previous step, which opens with what was saved.
    func onboardingBack() {
        guard case .onboarding(let step) = route, let previous = step.previous else { return }
        route = .onboarding(previous)
    }

    /// Temporary, until S3 and S3b exist: run the launch check again without onboarding, to reach the app.
    func skipOnboardingForNow() {
        isSkippingOnboarding = true
        route = .splash
    }

    /// Signs out from any screen, including ones where the chat session was never connected.
    func signOut() {
        isSkippingOnboarding = false
        session.signOut()
        authService?.signOut()
        route = .signIn
    }

    private func sessionChanged(isSignedIn: Bool) {
        if isSignedIn {
            if route == .splash || route == .signIn || route == .profileSetup {
                route = .main
            }
        } else {
            authService?.signOut()
            if route != .splash {
                route = .signIn
            }
        }
    }

    private func authUserChanged(userID: String?) {
        if userID != nil {
            // Just signed in on S1 (Google or email link): run the launch check again to pick the next screen.
            if route == .signIn {
                route = .splash
            }
        } else if route != .splash && route != .signIn {
            route = .signIn
        }
    }
}
