import Combine
import XCTest
@testable import PulseChat

/// Test-only auth service with scripted answers.
final class AuthServiceStub: AuthServiceProtocol {
    let userIDSubject = CurrentValueSubject<String?, Never>(nil)
    let linkErrorSubject = PassthroughSubject<AuthFlowError, Never>()
    var googleResult: Result<Void, AuthFlowError> = .success(())
    var signInResult: Result<Void, AuthFlowError> = .success(())
    var createResult: Result<Void, AuthFlowError> = .success(())
    var resetResult: Result<Void, AuthFlowError> = .success(())
    var takenUsernames: Set<String> = []
    var pendingError: AuthFlowError?
    var pendingCampusEmail: String?
    var currentUserDisplayName: String?
    var needsEmailVerification = false
    var currentUserEmail: String? = "alex@gmail.com"
    var verifiedResult: Result<Bool, AuthFlowError> = .success(false)
    var verificationSendResult: Result<Void, AuthFlowError> = .success(())
    private(set) var verificationSendCount = 0
    var setupResult: Result<Void, AuthFlowError> = .success(())
    private(set) var setupRequests: [(username: String?, password: String?)] = []
    private(set) var signInRequests: [(identifier: String, password: String)] = []
    private(set) var createRequests: [(username: String, email: String)] = []
    private(set) var resetRequests: [String] = []
    private(set) var availabilityChecks: [String] = []
    private(set) var signOutCount = 0

    var userIDPublisher: AnyPublisher<String?, Never> { userIDSubject.eraseToAnyPublisher() }
    var linkSignInErrorPublisher: AnyPublisher<AuthFlowError, Never> { linkErrorSubject.eraseToAnyPublisher() }

    func takePendingError() -> AuthFlowError? {
        defer { pendingError = nil }
        return pendingError
    }

    func signInWithGoogle() -> AnyPublisher<Void, AuthFlowError> {
        if case .success = googleResult { userIDSubject.send("uid-google") }
        return googleResult.publisher.eraseToAnyPublisher()
    }

    func signIn(identifier: String, password: String) -> AnyPublisher<Void, AuthFlowError> {
        signInRequests.append((identifier, password))
        if case .success = signInResult { userIDSubject.send("uid-password") }
        return signInResult.publisher.eraseToAnyPublisher()
    }

    func isUsernameAvailable(_ username: String) -> AnyPublisher<Bool, AuthFlowError> {
        availabilityChecks.append(username)
        return Just(!takenUsernames.contains(username))
            .setFailureType(to: AuthFlowError.self)
            .eraseToAnyPublisher()
    }

    func createAccount(username: String, email: String, password: String) -> AnyPublisher<Void, AuthFlowError> {
        createRequests.append((username, email))
        return createResult.publisher.eraseToAnyPublisher()
    }

    func sendEmailVerification() -> AnyPublisher<Void, AuthFlowError> {
        verificationSendCount += 1
        return verificationSendResult.publisher.eraseToAnyPublisher()
    }

    func refreshEmailVerified() -> AnyPublisher<Bool, AuthFlowError> {
        verifiedResult.publisher.eraseToAnyPublisher()
    }

    func completeAccountSetup(username: String?, password: String?) -> AnyPublisher<Void, AuthFlowError> {
        setupRequests.append((username, password))
        return setupResult.publisher.eraseToAnyPublisher()
    }

    func sendPasswordReset(identifier: String) -> AnyPublisher<Void, AuthFlowError> {
        resetRequests.append(identifier)
        return resetResult.publisher.eraseToAnyPublisher()
    }

    func sendCampusSignInLink(to email: String) -> AnyPublisher<Void, AuthFlowError> {
        Just(()).setFailureType(to: AuthFlowError.self).eraseToAnyPublisher()
    }

    func handleOpenURL(_ url: URL) -> Bool { false }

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
        XCTAssertFalse(FirebaseAuthService.isValidUsername("ab"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername("Sam"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername("sam smith"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername("sam/../x"))
        XCTAssertFalse(FirebaseAuthService.isValidUsername(String(repeating: "a", count: 21)))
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

    // MARK: - Sign in

    func testContinueNeedsIdentifierAndPassword() {
        let viewModel = SignInViewModel(authService: AuthServiceStub())
        XCTAssertFalse(viewModel.canContinue)

        viewModel.identifier = "sam_99"
        XCTAssertFalse(viewModel.canContinue)

        viewModel.password = "secret123"
        XCTAssertTrue(viewModel.canContinue)

        viewModel.identifier = "   "
        XCTAssertFalse(viewModel.canContinue)
    }

    func testSignInPassesIdentifierAndPassword() {
        let service = AuthServiceStub()
        let viewModel = SignInViewModel(authService: service)
        viewModel.identifier = "sam_99"
        viewModel.password = "secret123"

        viewModel.signIn()

        awaitValue(viewModel.$isSigningIn.dropFirst(), equals: false)
        XCTAssertEqual(service.signInRequests.first?.identifier, "sam_99")
        XCTAssertEqual(service.signInRequests.first?.password, "secret123")
        XCTAssertNil(viewModel.errorMessage)
    }

    func testWrongPasswordShowsErrorAndClearsPassword() {
        let service = AuthServiceStub()
        service.signInResult = .failure(.wrongCredentials)
        let viewModel = SignInViewModel(authService: service)
        viewModel.identifier = "sam@gmail.com"
        viewModel.password = "nope"

        viewModel.signIn()

        awaitValue(viewModel.$errorMessage, equals: AuthFlowError.wrongCredentials.userMessage)
        XCTAssertEqual(viewModel.password, "")
    }

    func testCancelledGoogleSignInShowsNoError() {
        let service = AuthServiceStub()
        service.googleResult = .failure(.cancelled)
        let viewModel = SignInViewModel(authService: service)

        viewModel.signInWithGoogle()

        awaitValue(viewModel.$isSigningInWithGoogle.dropFirst(), equals: false)
        XCTAssertNil(viewModel.errorMessage)
    }

    func testPendingErrorFromUndoneSignUpIsShown() {
        let service = AuthServiceStub()
        service.pendingError = .usernameTaken

        let viewModel = SignInViewModel(authService: service)

        XCTAssertEqual(viewModel.errorMessage, AuthFlowError.usernameTaken.userMessage)
        XCTAssertNil(service.pendingError)
    }

    // MARK: - Forgot password

    func testResetStartsFromTypedIdentifierAndConfirms() {
        let service = AuthServiceStub()
        let viewModel = SignInViewModel(authService: service)
        viewModel.identifier = " sam_99 "

        viewModel.prepareReset()
        XCTAssertEqual(viewModel.resetIdentifier, "sam_99")

        viewModel.sendReset()

        awaitValue(viewModel.$resetState, equals: .sent)
        XCTAssertEqual(service.resetRequests, ["sam_99"])
    }

    func testResetErrorIsShown() {
        let service = AuthServiceStub()
        service.resetResult = .failure(.offline)
        let viewModel = SignInViewModel(authService: service)
        viewModel.resetIdentifier = "sam@gmail.com"

        viewModel.sendReset()

        awaitValue(viewModel.$resetErrorMessage, equals: AuthFlowError.offline.userMessage)
        XCTAssertEqual(viewModel.resetState, .editing)
    }

    // MARK: - Create account

    func testUsernameAvailabilityIsChecked() {
        let service = AuthServiceStub()
        service.takenUsernames = ["taken_name"]
        let viewModel = CreateAccountViewModel(authService: service, debounce: .milliseconds(10))

        viewModel.username = "ab"
        XCTAssertEqual(viewModel.usernameStatus, .invalid)

        viewModel.username = "Taken_Name"
        awaitValue(viewModel.$usernameStatus, equals: .taken)

        viewModel.username = "fresh_name"
        awaitValue(viewModel.$usernameStatus, equals: .available)
        XCTAssertEqual(service.availabilityChecks.last, "fresh_name")
    }

    func testCreateNeedsMatchingPasswordsAndValidEmail() {
        let service = AuthServiceStub()
        let viewModel = CreateAccountViewModel(authService: service, debounce: .milliseconds(10))
        viewModel.username = "fresh_name"
        awaitValue(viewModel.$usernameStatus, equals: .available)

        viewModel.email = "sam@gmail.com"
        viewModel.password = "longenough"
        viewModel.confirmPassword = "different!"
        XCTAssertFalse(viewModel.canCreate)
        XCTAssertEqual(viewModel.passwordHint, AuthFlowError.passwordsDontMatch.userMessage)

        viewModel.confirmPassword = "longenough"
        XCTAssertTrue(viewModel.canCreate)

        viewModel.password = "short"
        viewModel.confirmPassword = "short"
        XCTAssertFalse(viewModel.canCreate)
        XCTAssertEqual(viewModel.passwordHint, AuthFlowError.weakPassword.userMessage)

        viewModel.password = "longenough"
        viewModel.confirmPassword = "longenough"
        viewModel.email = "not-an-email"
        XCTAssertFalse(viewModel.canCreate)
    }

    func testCreateAccountSendsDetailsAndShowsTakenError() {
        let service = AuthServiceStub()
        service.createResult = .failure(.usernameTaken)
        let viewModel = CreateAccountViewModel(authService: service, debounce: .milliseconds(10))
        viewModel.username = "fresh_name"
        awaitValue(viewModel.$usernameStatus, equals: .available)
        viewModel.email = "sam@gmail.com"
        viewModel.password = "longenough"
        viewModel.confirmPassword = "longenough"

        viewModel.createAccount()

        awaitValue(viewModel.$errorMessage, equals: AuthFlowError.usernameTaken.userMessage)
        XCTAssertEqual(service.createRequests.first?.username, "fresh_name")
        XCTAssertEqual(service.createRequests.first?.email, "sam@gmail.com")
        XCTAssertEqual(viewModel.usernameStatus, .taken)
    }

    // MARK: - Finish setting up (new Google accounts)

    func testAccountSetupSuggestsUsernameFromGoogleName() {
        let service = AuthServiceStub()
        service.currentUserDisplayName = "Sai Sree"
        let viewModel = AccountSetupViewModel(authService: service, needs: .init(needsUsername: true, needsPassword: true))
        XCTAssertEqual(viewModel.username, "sai.sree")
    }

    func testAccountSetupNeedsAvailableUsernameAndMatchingPasswords() {
        let service = AuthServiceStub()
        let viewModel = AccountSetupViewModel(
            authService: service,
            needs: .init(needsUsername: true, needsPassword: true),
            debounce: .milliseconds(10)
        )
        viewModel.username = "night_owl"
        awaitValue(viewModel.$usernameStatus, equals: .available)
        XCTAssertFalse(viewModel.canContinue)

        viewModel.password = "longenough"
        viewModel.confirmPassword = "different1"
        XCTAssertFalse(viewModel.canContinue)

        viewModel.confirmPassword = "longenough"
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$isFinished, equals: true)
        XCTAssertEqual(service.setupRequests.first?.username, "night_owl")
        XCTAssertEqual(service.setupRequests.first?.password, "longenough")
    }

    func testAccountSetupShowsTakenUsername() {
        let service = AuthServiceStub()
        service.takenUsernames = ["taken_name"]
        let viewModel = AccountSetupViewModel(
            authService: service,
            needs: .init(needsUsername: true, needsPassword: false),
            debounce: .milliseconds(10)
        )
        viewModel.username = "taken_name"

        awaitValue(viewModel.$usernameStatus, equals: .taken)
        XCTAssertFalse(viewModel.canContinue)
    }

    func testAccountSetupAsksOnlyForPasswordWhenUsernameExists() {
        let service = AuthServiceStub()
        let viewModel = AccountSetupViewModel(authService: service, needs: .init(needsUsername: false, needsPassword: true))
        viewModel.password = "longenough"
        viewModel.confirmPassword = "longenough"
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$isFinished, equals: true)
        XCTAssertNil(service.setupRequests.first?.username ?? nil)
    }

    func testAccountSetupFailureShowsMessage() {
        let service = AuthServiceStub()
        service.setupResult = .failure(.signInAgainToSetPassword)
        let viewModel = AccountSetupViewModel(authService: service, needs: .init(needsUsername: false, needsPassword: true))
        viewModel.password = "longenough"
        viewModel.confirmPassword = "longenough"
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$errorMessage, equals: AuthFlowError.signInAgainToSetPassword.userMessage)
        XCTAssertFalse(viewModel.isFinished)
    }

    // MARK: - Verify email

    func testVerifyEmailNotYetVerifiedShowsMessage() {
        let service = AuthServiceStub()
        service.verifiedResult = .success(false)
        let viewModel = VerifyEmailViewModel(authService: service, cooldownSeconds: 0)
        XCTAssertEqual(viewModel.email, "alex@gmail.com")

        viewModel.checkVerified()

        awaitValue(viewModel.$isChecking, equals: false)
        XCTAssertFalse(viewModel.isVerified)
        XCTAssertTrue(viewModel.isError)
        XCTAssertNotNil(viewModel.message)
    }

    func testVerifyEmailVerifiedFlipsFlag() {
        let service = AuthServiceStub()
        service.verifiedResult = .success(true)
        let viewModel = VerifyEmailViewModel(authService: service, cooldownSeconds: 0)

        viewModel.checkVerified()

        awaitValue(viewModel.$isVerified, equals: true)
    }

    func testVerifyEmailQuietCheckShowsNoMessage() {
        let service = AuthServiceStub()
        service.verifiedResult = .success(false)
        let viewModel = VerifyEmailViewModel(authService: service, cooldownSeconds: 0)

        viewModel.checkVerified(quietly: true)

        let exp = expectation(description: "settle")
        DispatchQueue.main.async { exp.fulfill() }
        wait(for: [exp], timeout: 1)
        XCTAssertNil(viewModel.message)
    }

    func testResendWaitsForCooldown() {
        let service = AuthServiceStub()
        let blocked = VerifyEmailViewModel(authService: service, cooldownSeconds: 60)
        XCTAssertFalse(blocked.canResend)
        blocked.resend()
        XCTAssertEqual(service.verificationSendCount, 0)

        let ready = VerifyEmailViewModel(authService: service, cooldownSeconds: 0)
        ready.resend()
        XCTAssertEqual(service.verificationSendCount, 1)
        awaitValue(ready.$isError, equals: false)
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
