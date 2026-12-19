import Combine
import XCTest
@testable import PulseChat

/// Test-only auth service with scripted answers.
final class AuthServiceStub: AuthServiceProtocol {
    let userIDSubject = CurrentValueSubject<String?, Never>(nil)
    let linkErrorSubject = PassthroughSubject<AuthFlowError, Never>()
    var googleResult: Result<Void, AuthFlowError> = .success(())
    var claimResult: Result<Void, AuthFlowError> = .success(())
    var takenUsernames: Set<String> = []
    var pendingCampusEmail: String?
    var currentUserDisplayName: String?
    private(set) var claimRequests: [String] = []
    private(set) var availabilityChecks: [String] = []
    private(set) var signOutCount = 0
    var reauthResult: Result<Void, AuthFlowError> = .success(())
    var deleteAccountResult: Result<Void, AuthFlowError> = .success(())
    private(set) var deleteAccountCalls = 0

    var userIDPublisher: AnyPublisher<String?, Never> { userIDSubject.eraseToAnyPublisher() }
    var linkSignInErrorPublisher: AnyPublisher<AuthFlowError, Never> { linkErrorSubject.eraseToAnyPublisher() }

    func signInWithGoogle() -> AnyPublisher<Void, AuthFlowError> {
        if case .success = googleResult { userIDSubject.send("uid-google") }
        return googleResult.publisher.eraseToAnyPublisher()
    }

    func isUsernameAvailable(_ username: String) -> AnyPublisher<Bool, AuthFlowError> {
        availabilityChecks.append(username)
        return Just(!takenUsernames.contains(username))
            .setFailureType(to: AuthFlowError.self)
            .eraseToAnyPublisher()
    }

    func claimUsername(_ username: String) -> AnyPublisher<Void, AuthFlowError> {
        claimRequests.append(username)
        return claimResult.publisher.eraseToAnyPublisher()
    }

    func sendCampusSignInLink(to email: String) -> AnyPublisher<Void, AuthFlowError> {
        Just(()).setFailureType(to: AuthFlowError.self).eraseToAnyPublisher()
    }

    func handleOpenURL(_ url: URL) -> Bool { false }

    func reauthenticateWithGoogle() -> AnyPublisher<Void, AuthFlowError> {
        reauthResult.publisher.eraseToAnyPublisher()
    }

    func deleteAccount() -> AnyPublisher<Void, AuthFlowError> {
        deleteAccountCalls += 1
        return deleteAccountResult.publisher.eraseToAnyPublisher()
    }

    func signOut() {
        signOutCount += 1
        userIDSubject.send(nil)
    }
}

final class SignInViewModelTests: XCTestCase {
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        cancellables = []
    }

    override func tearDown() {
        cancellables = nil
        super.tearDown()
    }

    // MARK: - Helpers in FirebaseAuthService

    func testEmailDomainParsing() {
        XCTAssertEqual(FirebaseAuthService.emailDomain(of: "sam@cs.uni.edu"), "cs.uni.edu")
        XCTAssertNil(FirebaseAuthService.emailDomain(of: "sam"))
        XCTAssertNil(FirebaseAuthService.emailDomain(of: "@uni.edu"))
        XCTAssertNil(FirebaseAuthService.emailDomain(of: "sam@uni"))
        XCTAssertNil(FirebaseAuthService.emailDomain(of: "sam@uni.edu."))
        XCTAssertNil(FirebaseAuthService.emailDomain(of: "s am@uni.edu"))
        XCTAssertNil(FirebaseAuthService.emailDomain(of: "a@b@uni.edu"))
    }

    func testUsernameRules() {
        XCTAssertEqual(FirebaseAuthService.normalizedUsername("  Sam_99 "), "sam_99")
        XCTAssertTrue(FirebaseAuthService.isValidUsername("sam_99"))
        XCTAssertTrue(FirebaseAuthService.isValidUsername("night.owl"))
        XCTAssertTrue(FirebaseAuthService.isValidUsername("abc"))
        XCTAssertTrue(FirebaseAuthService.isValidUsername(String(repeating: "a", count: 20)))
        XCTAssertFalse(FirebaseAuthService.isValidUsername("ab"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername("Sam"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername("sam smith"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername("sam/../x"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername("night..owl"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername(".sam"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername("sam_"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername(String(repeating: "a", count: 21)))
    }

    func testReservedUsernamesAreValidButNeverFree() {
        XCTAssertTrue(FirebaseAuthService.isValidUsername("admin"))
        XCTAssertTrue(FirebaseAuthService.reservedUsernames.contains("admin"))
        XCTAssertTrue(FirebaseAuthService.reservedUsernames.contains("pulsechat"))
    }

    func testCampusDomainCandidatesIncludeParents() {
        XCTAssertEqual(FirebaseAuthService.campusDomainCandidates(for: "cs.uni.edu"), ["cs.uni.edu", "uni.edu"])
        XCTAssertEqual(FirebaseAuthService.campusDomainCandidates(for: "uni.edu"), ["uni.edu"])
    }

    func testVersionLabelComesFromTheAppBundle() {
        let info = Bundle.main.infoDictionary
        XCTAssertEqual(AppVersion.version, info?["CFBundleShortVersionString"] as? String)
        XCTAssertEqual(AppVersion.build, info?["CFBundleVersion"] as? String)
        XCTAssertEqual(AppVersion.displayString, "Version \(AppVersion.version) (\(AppVersion.build))")
        XCTAssertFalse(AppVersion.version.contains("$("), "Build setting wasn't substituted")
    }

    // MARK: - S1 sign-in

    func testGoogleSignInSuccessMovesOn() {
        let service = AuthServiceStub()
        let viewModel = SignInViewModel(authService: service)

        viewModel.signInWithGoogle()

        awaitValue(viewModel.$didSignIn, equals: true)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertFalse(viewModel.isSigningInWithGoogle)
    }

    func testCancelledGoogleSignInShowsNoError() {
        let service = AuthServiceStub()
        service.googleResult = .failure(.cancelled)
        let viewModel = SignInViewModel(authService: service)

        viewModel.signInWithGoogle()

        awaitValue(viewModel.$isSigningInWithGoogle.dropFirst(), equals: false)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertFalse(viewModel.didSignIn)
    }

    func testFailedGoogleSignInShowsMessage() {
        let service = AuthServiceStub()
        service.googleResult = .failure(.offline)
        let viewModel = SignInViewModel(authService: service)

        viewModel.signInWithGoogle()

        awaitValue(viewModel.$errorMessage, equals: AuthFlowError.offline.userMessage)
        XCTAssertFalse(viewModel.didSignIn)
    }

    func testEmailLinkErrorIsShown() {
        let service = AuthServiceStub()
        let viewModel = SignInViewModel(authService: service)

        service.linkErrorSubject.send(.linkExpired)

        XCTAssertEqual(viewModel.errorMessage, AuthFlowError.linkExpired.userMessage)
    }

    // MARK: - Choose a username

    func testUsernameStartsEmptyEvenWithAGoogleName() {
        let service = AuthServiceStub()
        service.currentUserDisplayName = "Alex Smith"

        let viewModel = AccountSetupViewModel(authService: service, debounce: .milliseconds(10))

        XCTAssertEqual(viewModel.username, "", "Never suggest a name from the user's real name")
        XCTAssertEqual(viewModel.usernameStatus, .empty)
        XCTAssertFalse(viewModel.canContinue)
    }

    func testUsernameAvailabilityIsChecked() {
        let service = AuthServiceStub()
        service.takenUsernames = ["taken_name"]
        let viewModel = AccountSetupViewModel(authService: service, debounce: .milliseconds(10))

        viewModel.username = "ab"
        XCTAssertEqual(viewModel.usernameStatus, .invalid)
        XCTAssertFalse(viewModel.canContinue)

        viewModel.username = "Taken_Name"
        awaitValue(viewModel.$usernameStatus, equals: .taken)
        XCTAssertFalse(viewModel.canContinue)

        viewModel.username = "fresh_name"
        awaitValue(viewModel.$canContinue, equals: true)
        XCTAssertEqual(viewModel.usernameStatus, .available)
        XCTAssertEqual(service.availabilityChecks.last, "fresh_name")
    }

    func testSaveClaimsUsernameAndFinishes() {
        let service = AuthServiceStub()
        let viewModel = AccountSetupViewModel(authService: service, debounce: .milliseconds(10))
        viewModel.username = "night.owl"
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$isFinished, equals: true)
        XCTAssertEqual(service.claimRequests, ["night.owl"])
    }

    func testUsernameTakenWhileSavingShowsMessage() {
        let service = AuthServiceStub()
        service.claimResult = .failure(.usernameTaken)
        let viewModel = AccountSetupViewModel(authService: service, debounce: .milliseconds(10))
        viewModel.username = "night.owl"
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$errorMessage, equals: AuthFlowError.usernameTaken.userMessage)
        XCTAssertEqual(viewModel.usernameStatus, .taken)
        XCTAssertFalse(viewModel.isFinished)
    }

    func testRetryWithADifferentNameShowsTheSavedOne() {
        let service = AuthServiceStub()
        service.claimResult = .failure(.alreadyHasUsername("first_pick"))
        let viewModel = AccountSetupViewModel(authService: service, debounce: .milliseconds(10))
        viewModel.username = "second_pick"
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$errorMessage, equals: AuthFlowError.alreadyHasUsername("first_pick").userMessage)
        XCTAssertEqual(viewModel.username, "first_pick")
        XCTAssertFalse(viewModel.isFinished)
    }

    func testOfflineSaveShowsMessage() {
        let service = AuthServiceStub()
        service.claimResult = .failure(.offline)
        let viewModel = AccountSetupViewModel(authService: service, debounce: .milliseconds(10))
        viewModel.username = "night.owl"
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$errorMessage, equals: AuthFlowError.offline.userMessage)
        XCTAssertFalse(viewModel.isFinished)
    }

    // MARK: - Helpers

    private func awaitValue<P: Publisher>(_ publisher: P, equals expected: P.Output, timeout: TimeInterval = 1.0)
    where P.Output: Equatable, P.Failure == Never {
        let exp = expectation(description: "Value \(String(describing: expected))")
        publisher
            .first(where: { $0 == expected })
            .sink { _ in exp.fulfill() }
            .store(in: &cancellables)
        wait(for: [exp], timeout: timeout)
    }
}
