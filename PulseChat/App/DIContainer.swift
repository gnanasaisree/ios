import Foundation

/// Switches for features that are still being built.
struct FeatureFlags {
    /// Onboarding (S2 to S3b). On: signed-in users without a finished profile go to their saved step.
    /// Off: the splash sends users without a profile to the old nickname screen and never reads onboarding progress.
    var onboardingEnabled: Bool = true
}

/// Holds the app's services and builds view models from them.
/// Tests and previews create one with stub services.
final class DIContainer {
    let featureFlags: FeatureFlags
    let chatService: ChatServiceProtocol
    let launchService: LaunchServiceProtocol
    let authService: AuthServiceProtocol
    let profileService: ProfileServiceProtocol

    init(
        featureFlags: FeatureFlags,
        chatService: ChatServiceProtocol,
        launchService: LaunchServiceProtocol,
        authService: AuthServiceProtocol,
        profileService: ProfileServiceProtocol
    ) {
        self.featureFlags = featureFlags
        self.chatService = chatService
        self.launchService = launchService
        self.authService = authService
        self.profileService = profileService
    }

    /// The real Firebase-backed services. Call only after `FirebaseApp.configure()`.
    static func live() -> DIContainer {
        DIContainer(
            featureFlags: FeatureFlags(),
            chatService: FirebaseChatService(),
            launchService: FirebaseLaunchService(),
            authService: FirebaseAuthService(),
            profileService: FirebaseProfileService()
        )
    }

    /// `skipOnboarding`: the temporary "Skip to the app for now" on screens not built yet.
    func makeSplashViewModel(skipOnboarding: Bool = false) -> SplashViewModel {
        SplashViewModel(
            launchService: launchService,
            onboardingEnabled: featureFlags.onboardingEnabled && !skipOnboarding
        )
    }

    func makeIdentityViewModel() -> IdentityViewModel {
        IdentityViewModel(profileService: profileService)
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
