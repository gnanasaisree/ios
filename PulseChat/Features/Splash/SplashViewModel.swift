import Combine
import Foundation

/// Where the splash screen sends the user.
enum SplashDestination: Equatable {
    case signIn
    /// Signed in with Google, but no username claimed yet.
    case chooseUsername
    case profileSetup
    case onboarding(OnboardingStep)
    case main(User)
}

/// Works out where to send the user at launch: auth state → username → user document → destination.
/// Shows the splash for at least `minimumDisplay` seconds and gives up after `timeout` seconds.
final class SplashViewModel: ObservableObject {
    enum State: Equatable {
        case loading
        case failed(String)
    }

    @Published private(set) var state: State = .loading
    @Published private(set) var destination: SplashDestination?

    private let launchService: LaunchServiceProtocol
    private let onboardingEnabled: Bool
    private let minimumDisplay: TimeInterval
    private let timeout: TimeInterval
    private var cancellable: AnyCancellable?

    init(
        launchService: LaunchServiceProtocol,
        onboardingEnabled: Bool,
        minimumDisplay: TimeInterval = 0.8,
        timeout: TimeInterval = 10
    ) {
        self.launchService = launchService
        self.onboardingEnabled = onboardingEnabled
        self.minimumDisplay = minimumDisplay
        self.timeout = timeout
    }

    /// Starts the launch check. Also used by "Try again".
    func start() {
        cancellable?.cancel()
        state = .loading
        destination = nil

        let onboardingEnabled = self.onboardingEnabled
        let resolution: AnyPublisher<SplashDestination, LaunchError>
        if let uid = launchService.signedInUserID {
            let launchService = self.launchService
            resolution = launchService.hasUsername(uid: uid)
                .flatMap { hasUsername -> AnyPublisher<SplashDestination, LaunchError> in
                    guard hasUsername else {
                        return Just(.chooseUsername)
                            .setFailureType(to: LaunchError.self)
                            .eraseToAnyPublisher()
                    }
                    return launchService.loadProfile(uid: uid, includeOnboarding: onboardingEnabled)
                        .map { Self.destination(for: $0, onboardingEnabled: onboardingEnabled) }
                        .eraseToAnyPublisher()
                }
                .eraseToAnyPublisher()
        } else {
            resolution = Just(.signIn)
                .setFailureType(to: LaunchError.self)
                .eraseToAnyPublisher()
        }

        let minimumDelay = Just(())
            .delay(for: .seconds(minimumDisplay), scheduler: DispatchQueue.main)
            .setFailureType(to: LaunchError.self)

        cancellable = resolution
            .timeout(.seconds(timeout), scheduler: DispatchQueue.main, customError: { .timeout })
            .zip(minimumDelay)
            .map(\.0)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    if case .failure(let error) = completion {
                        self?.state = .failed(error.userMessage)
                    }
                },
                receiveValue: { [weak self] destination in
                    self?.destination = destination
                }
            )
    }

    /// The routing rule for a signed-in user.
    /// No user document → S2 (or the nickname screen while onboarding is off) · unfinished onboarding → saved step · otherwise → main.
    static func destination(for profile: LaunchProfile?, onboardingEnabled: Bool) -> SplashDestination {
        guard let profile else {
            return onboardingEnabled ? .onboarding(.identity) : .profileSetup
        }
        if onboardingEnabled && !profile.onboardingComplete {
            return .onboarding(profile.onboardingStep ?? .identity)
        }
        return .main(profile.user)
    }
}
