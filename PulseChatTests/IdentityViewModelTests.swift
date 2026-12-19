import Combine
import XCTest
@testable import PulseChat

/// Test-only profile service with scripted answers.
final class ProfileServiceStub: ProfileServiceProtocol {
    var takenHandles: Set<String> = []
    var saved: IdentityDetails?
    var saveResult: Result<Void, ProfileError> = .success(())
    private(set) var saveRequests: [IdentityDetails] = []
    private(set) var availabilityChecks: [String] = []

    func isHandleAvailable(_ handle: String) -> AnyPublisher<Bool, ProfileError> {
        availabilityChecks.append(handle)
        return Just(!takenHandles.contains(Handle.key(for: handle)))
            .setFailureType(to: ProfileError.self)
            .eraseToAnyPublisher()
    }

    func loadIdentity() -> AnyPublisher<IdentityDetails?, ProfileError> {
        Just(saved).setFailureType(to: ProfileError.self).eraseToAnyPublisher()
    }

    func saveIdentity(_ identity: IdentityDetails) -> AnyPublisher<Void, ProfileError> {
        saveRequests.append(identity)
        return saveResult.publisher.eraseToAnyPublisher()
    }
}

final class IdentityViewModelTests: XCTestCase {
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        cancellables = []
    }

    override func tearDown() {
        cancellables = nil
        super.tearDown()
    }

    // MARK: - Handle

    func testGeneratedHandlesFollowAdjectiveNounNumber() {
        for _ in 0..<200 {
            let handle = Handle.generate()
            XCTAssertNotNil(handle.range(of: "^[A-Z][a-z]+[A-Z][a-z]+_[1-9][0-9]$", options: .regularExpression), handle)
            XCTAssertTrue(Handle.isValid(handle), handle)
        }
    }

    func testHandleRulesAndCaseInsensitiveKey() {
        XCTAssertTrue(Handle.isValid("QuietComet_42"))
        XCTAssertTrue(Handle.isValid("abc"))
        XCTAssertFalse(Handle.isValid("ab"))
        XCTAssertFalse(Handle.isValid("4Comet"))
        XCTAssertFalse(Handle.isValid("Quiet Comet"))
        XCTAssertFalse(Handle.isValid("Quiet.Comet"))
        XCTAssertFalse(Handle.isValid(String(repeating: "a", count: 21)))
        XCTAssertEqual(Handle.key(for: " QuietComet_42 "), "quietcomet_42")
    }

    // MARK: - Form

    func testNewAccountStartsWithGeneratedHandleAndShuffleChangesIt() {
        var handles = ["QuietComet_42", "LunarDrift_31"]
        let viewModel = IdentityViewModel(profileService: ProfileServiceStub(), makeHandle: { handles.removeFirst() })

        XCTAssertEqual(viewModel.handle, "QuietComet_42")
        XCTAssertFalse(viewModel.isLoading)

        viewModel.shuffle()
        XCTAssertEqual(viewModel.handle, "LunarDrift_31")
    }

    func testSavedIdentityFillsTheForm() {
        let service = ProfileServiceStub()
        service.saved = IdentityDetails(handle: "NightOwl_17", age: 21, gender: .woman, showMe: .everyone)

        let viewModel = IdentityViewModel(profileService: service, makeHandle: { "Unused_10" })

        XCTAssertEqual(viewModel.handle, "NightOwl_17")
        XCTAssertEqual(viewModel.age, 21)
        XCTAssertEqual(viewModel.gender, .woman)
        XCTAssertEqual(viewModel.showMe, .everyone)
    }

    func testTakenHandleBlocksContinue() {
        let service = ProfileServiceStub()
        service.takenHandles = ["quietcomet_42"]
        let viewModel = IdentityViewModel(profileService: service, debounce: .milliseconds(10), makeHandle: { "QuietComet_42" })
        viewModel.age = 20
        viewModel.gender = .man
        viewModel.showMe = .women

        awaitValue(viewModel.$handleStatus, equals: .taken)
        XCTAssertFalse(viewModel.canContinue)
    }

    func testContinueNeedsEveryField() {
        let viewModel = IdentityViewModel(profileService: ProfileServiceStub(), debounce: .milliseconds(10), makeHandle: { "QuietComet_42" })
        awaitValue(viewModel.$handleStatus, equals: .available)
        XCTAssertFalse(viewModel.canContinue)

        viewModel.age = 19
        viewModel.gender = .nonBinary
        XCTAssertFalse(viewModel.canContinue)

        viewModel.showMe = .everyone
        awaitValue(viewModel.$canContinue, equals: true)
    }

    func testSaveSendsDetailsAndFinishes() {
        let service = ProfileServiceStub()
        let viewModel = IdentityViewModel(profileService: service, debounce: .milliseconds(10), makeHandle: { "QuietComet_42" })
        viewModel.age = 23
        viewModel.gender = .woman
        viewModel.showMe = .men
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$isFinished, equals: true)
        XCTAssertEqual(service.saveRequests.first, IdentityDetails(handle: "QuietComet_42", age: 23, gender: .woman, showMe: .men))
    }

    func testHandleTakenWhileSavingShowsMessage() {
        let service = ProfileServiceStub()
        service.saveResult = .failure(.handleTaken)
        let viewModel = IdentityViewModel(profileService: service, debounce: .milliseconds(10), makeHandle: { "QuietComet_42" })
        viewModel.age = 23
        viewModel.gender = .woman
        viewModel.showMe = .men
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$errorMessage, equals: ProfileError.handleTaken.userMessage)
        XCTAssertEqual(viewModel.handleStatus, .taken)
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
