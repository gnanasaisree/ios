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
    let locationService: LocationServiceProtocol
    let presenceService: PresenceServiceProtocol

    init(
        featureFlags: FeatureFlags,
        chatService: ChatServiceProtocol,
        launchService: LaunchServiceProtocol,
        authService: AuthServiceProtocol,
        profileService: ProfileServiceProtocol,
        locationService: LocationServiceProtocol,
        presenceService: PresenceServiceProtocol
    ) {
        self.featureFlags = featureFlags
        self.chatService = chatService
        self.launchService = launchService
        self.authService = authService
        self.profileService = profileService
        self.locationService = locationService
        self.presenceService = presenceService
    }

    /// The real Firebase-backed services. Call only after `FirebaseApp.configure()`.
    static func live() -> DIContainer {
        DIContainer(
            featureFlags: FeatureFlags(),
            chatService: FirebaseChatService(),
            launchService: FirebaseLaunchService(),
            authService: FirebaseAuthService(),
            profileService: FirebaseProfileService(),
            locationService: CoreLocationService(),
            presenceService: FirebasePresenceService()
        )
    }

    func makeSplashViewModel() -> SplashViewModel {
        SplashViewModel(
            launchService: launchService,
            onboardingEnabled: featureFlags.onboardingEnabled
        )
    }

    func makeIdentityViewModel() -> IdentityViewModel {
        IdentityViewModel(profileService: profileService)
    }

    func makeInterestsViewModel() -> InterestsViewModel {
        InterestsViewModel(profileService: profileService)
    }

    func makeLocationViewModel() -> LocationViewModel {
        LocationViewModel(profileService: profileService, locationService: locationService)
    }

    func makeMatchViewModel() -> MatchViewModel {
        MatchViewModel(
            profileService: profileService,
            presenceService: presenceService,
            locationService: locationService
        )
    }

    func makeSettingsViewModel() -> SettingsViewModel {
        SettingsViewModel(profileService: profileService, authService: authService)
    }

    func makeMatchPreferencesViewModel() -> MatchPreferencesViewModel {
        MatchPreferencesViewModel(profileService: profileService)
    }

    func makeBlockedPeopleViewModel() -> BlockedPeopleViewModel {
        BlockedPeopleViewModel(profileService: profileService)
    }

    func makeSignInViewModel() -> SignInViewModel {
        SignInViewModel(authService: authService)
    }

    func makeAccountSetupViewModel() -> AccountSetupViewModel {
        AccountSetupViewModel(authService: authService)
    }
}
