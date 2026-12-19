import Foundation

/// Switches for features that are still being built.
struct FeatureFlags {
    /// Turn on once the onboarding screens (S2 to S3b) exist. While off, the splash sends
    /// signed-in users without a profile to the old nickname screen, and never reads onboarding progress.
    var onboardingEnabled: Bool = false
}

/// Holds the app's services and builds view models from them.
/// Tests and previews create one with stub services.
final class DIContainer {
    let featureFlags: FeatureFlags
    let chatService: ChatServiceProtocol
    let launchService: LaunchServiceProtocol
    let authService: AuthServiceProtocol

    init(
        featureFlags: FeatureFlags,
        chatService: ChatServiceProtocol,
        launchService: LaunchServiceProtocol,
        authService: AuthServiceProtocol
    ) {
        self.featureFlags = featureFlags
        self.chatService = chatService
        self.launchService = launchService
        self.authService = authService
    }

    /// The real Firebase-backed services. Call only after `FirebaseApp.configure()`.
    static func live() -> DIContainer {
        DIContainer(
            featureFlags: FeatureFlags(),
            chatService: FirebaseChatService(),
            launchService: FirebaseLaunchService(),
            authService: FirebaseAuthService()
        )
    }

    func makeSplashViewModel() -> SplashViewModel {
        SplashViewModel(
            launchService: launchService,
            onboardingEnabled: featureFlags.onboardingEnabled
        )
    }

    func makeSignInViewModel() -> SignInViewModel {
        SignInViewModel(authService: authService)
    }

    func makeAccountSetupViewModel(needs: AccountSetupNeeds) -> AccountSetupViewModel {
        AccountSetupViewModel(authService: authService, needs: needs)
    }

    func makeVerifyEmailViewModel() -> VerifyEmailViewModel {
        VerifyEmailViewModel(authService: authService)
    }

    func makeCreateAccountViewModel() -> CreateAccountViewModel {
        CreateAccountViewModel(authService: authService)
    }
}
