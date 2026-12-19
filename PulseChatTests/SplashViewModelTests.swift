import Combine
import XCTest
@testable import PulseChat

/// Test-only launch service with a scripted answer.
private final class LaunchServiceStub: LaunchServiceProtocol {
    var signedInUserID: String?
    var needsEmailVerification = false
    var setupNeeds: AccountSetupNeeds = .complete
    var result: Result<LaunchProfile?, LaunchError> = .success(nil)
    var neverResponds = false
    private(set) var loadRequests: [(uid: String, includeOnboarding: Bool)] = []

    func loadAccountSetupNeeds(uid: String) -> AnyPublisher<AccountSetupNeeds, LaunchError> {
        if neverResponds {
            return Empty(completeImmediately: false).eraseToAnyPublisher()
        }
        return Just(setupNeeds).setFailureType(to: LaunchError.self).eraseToAnyPublisher()
    }

    func loadProfile(uid: String, includeOnboarding: Bool) -> AnyPublisher<LaunchProfile?, LaunchError> {
        loadRequests.append((uid, includeOnboarding))
        if neverResponds {
            return Empty(completeImmediately: false).eraseToAnyPublisher()
        }
        return result.publisher.eraseToAnyPublisher()
    }
}

final class SplashViewModelTests: XCTestCase {
    private let alex = User(id: "uid-alex", displayName: "Alex", avatarColorHex: "#4F46E5")
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        cancellables = []
    }

    override func tearDown() {
        cancellables = nil
        super.tearDown()
    }

    // MARK: - Routing rule

    func testRoutingRuleWithOnboardingEnabled() {
        XCTAssertEqual(SplashViewModel.destination(for: nil, onboardingEnabled: true), .onboarding(.identity))

        let notStarted = LaunchProfile(user: alex, onboardingStep: nil, onboardingComplete: false)
        XCTAssertEqual(SplashViewModel.destination(for: notStarted, onboardingEnabled: true), .onboarding(.identity))

        let halfway = LaunchProfile(user: alex, onboardingStep: .location, onboardingComplete: false)
        XCTAssertEqual(SplashViewModel.destination(for: halfway, onboardingEnabled: true), .onboarding(.location))

        let done = LaunchProfile(user: alex, onboardingStep: .location, onboardingComplete: true)
        XCTAssertEqual(SplashViewModel.destination(for: done, onboardingEnabled: true), .main(alex))
    }

    func testRoutingRuleWithOnboardingDisabledSkipsOnboarding() {
        XCTAssertEqual(SplashViewModel.destination(for: nil, onboardingEnabled: false), .profileSetup)

        let halfway = LaunchProfile(user: alex, onboardingStep: .interests, onboardingComplete: false)
        XCTAssertEqual(SplashViewModel.destination(for: halfway, onboardingEnabled: false), .main(alex))
    }

    // MARK: - Launch flow

    func testSignedOutGoesToSignInWithoutLoadingProfile() {
        let service = LaunchServiceStub()
        let viewModel = makeViewModel(service: service)

        viewModel.start()

        XCTAssertEqual(awaitDestination(viewModel), .signIn)
        XCTAssertTrue(service.loadRequests.isEmpty)
    }

    func testUnverifiedEmailAccountGoesToVerifyEmailWithoutLoadingProfile() {
        let service = LaunchServiceStub()
        service.signedInUserID = "uid-new"
        service.needsEmailVerification = true
        let viewModel = SplashViewModel(launchService: service, onboardingEnabled: true, minimumDisplay: 0)

        viewModel.start()

        XCTAssertEqual(awaitDestination(viewModel), .verifyEmail)
        XCTAssertTrue(service.loadRequests.isEmpty)
    }

    func testAccountWithoutUsernameOrPasswordGoesToAccountSetup() {
        let service = LaunchServiceStub()
        service.signedInUserID = "uid-google"
        service.setupNeeds = AccountSetupNeeds(needsUsername: true, needsPassword: true)
        let viewModel = SplashViewModel(launchService: service, onboardingEnabled: true, minimumDisplay: 0)

        viewModel.start()

        XCTAssertEqual(awaitDestination(viewModel), .accountSetup(service.setupNeeds))
        XCTAssertTrue(service.loadRequests.isEmpty)
    }

    func testSignedInUserWithProfileGoesToMain() {
        let service = LaunchServiceStub()
        service.signedInUserID = alex.id
        service.result = .success(LaunchProfile(user: alex, onboardingStep: nil, onboardingComplete: true))
        let viewModel = makeViewModel(service: service, onboardingEnabled: true)

        viewModel.start()

        XCTAssertEqual(awaitDestination(viewModel), .main(alex))
        XCTAssertEqual(service.loadRequests.first?.uid, alex.id)
        XCTAssertEqual(service.loadRequests.first?.includeOnboarding, true)
    }

    func testOfflineShowsErrorAndTryAgainRecovers() {
        let service = LaunchServiceStub()
        service.signedInUserID = alex.id
        service.result = .failure(.offline)
        let viewModel = makeViewModel(service: service)

        viewModel.start()

        XCTAssertEqual(awaitFailure(viewModel), LaunchError.offline.userMessage)
        XCTAssertNil(viewModel.destination)

        service.result = .success(LaunchProfile(user: alex, onboardingStep: nil, onboardingComplete: true))
        viewModel.start()

        XCTAssertEqual(viewModel.state, .loading)
        XCTAssertEqual(awaitDestination(viewModel), .main(alex))
    }

    func testNoAnswerTimesOut() {
        let service = LaunchServiceStub()
        service.signedInUserID = alex.id
        service.neverResponds = true
        let viewModel = makeViewModel(service: service, timeout: 0.1)

        viewModel.start()

        XCTAssertEqual(awaitFailure(viewModel), LaunchError.timeout.userMessage)
        XCTAssertNil(viewModel.destination)
    }

    func testSplashStaysForMinimumDisplayTime() {
        let service = LaunchServiceStub()
        let viewModel = makeViewModel(service: service, minimumDisplay: 0.4)
        let started = Date()

        viewModel.start()

        XCTAssertEqual(awaitDestination(viewModel), .signIn)
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(started), 0.35)
    }

    // MARK: - Helpers

    private func makeViewModel(
        service: LaunchServiceStub,
        onboardingEnabled: Bool = false,
        minimumDisplay: TimeInterval = 0,
        timeout: TimeInterval = 2
    ) -> SplashViewModel {
        SplashViewModel(
            launchService: service,
            onboardingEnabled: onboardingEnabled,
            minimumDisplay: minimumDisplay,
            timeout: timeout
        )
    }

    private func awaitDestination(_ viewModel: SplashViewModel) -> SplashDestination? {
        let exp = expectation(description: "Splash picks a destination")
        var received: SplashDestination?
        viewModel.$destination
            .compactMap { $0 }
            .first()
            .sink { destination in
                received = destination
                exp.fulfill()
            }
            .store(in: &cancellables)
        wait(for: [exp], timeout: 2.0)
        return received
    }

    private func awaitFailure(_ viewModel: SplashViewModel) -> String? {
        let exp = expectation(description: "Splash shows an error")
        var message: String?
        viewModel.$state
            .compactMap { state -> String? in
                if case .failed(let text) = state { return text }
                return nil
            }
            .first()
            .sink { text in
                message = text
                exp.fulfill()
            }
            .store(in: &cancellables)
        wait(for: [exp], timeout: 2.0)
        return message
    }
}
