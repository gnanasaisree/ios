import Combine
import XCTest
@testable import PulseChat

/// Test-only profile service with scripted answers.
final class ProfileServiceStub: ProfileServiceProtocol {
    var saved: IdentityDetails?
    var saveResult: Result<Void, ProfileError> = .success(())
    private(set) var saveRequests: [IdentityDetails] = []
    var savedInterests: InterestsDetails?
    var saveInterestsResult: Result<Void, ProfileError> = .success(())
    private(set) var interestsSaveRequests: [InterestsDetails] = []
    var savedLocation = SavedLocation(maxDistanceKm: nil, isCampusVerified: false)
    var saveLocationResult: Result<Void, ProfileError> = .success(())
    private(set) var locationSaveRequests: [LocationChoice] = []

    func loadIdentity() -> AnyPublisher<IdentityDetails?, ProfileError> {
        Just(saved).setFailureType(to: ProfileError.self).eraseToAnyPublisher()
    }

    func saveIdentity(_ identity: IdentityDetails) -> AnyPublisher<Void, ProfileError> {
        saveRequests.append(identity)
        return saveResult.publisher.eraseToAnyPublisher()
    }

    func loadInterests() -> AnyPublisher<InterestsDetails?, ProfileError> {
        Just(savedInterests).setFailureType(to: ProfileError.self).eraseToAnyPublisher()
    }

    func saveInterests(_ details: InterestsDetails) -> AnyPublisher<Void, ProfileError> {
        interestsSaveRequests.append(details)
        return saveInterestsResult.publisher.eraseToAnyPublisher()
    }

    func loadLocation() -> AnyPublisher<SavedLocation, ProfileError> {
        Just(savedLocation).setFailureType(to: ProfileError.self).eraseToAnyPublisher()
    }

    func saveLocation(_ choice: LocationChoice) -> AnyPublisher<Void, ProfileError> {
        locationSaveRequests.append(choice)
        return saveLocationResult.publisher.eraseToAnyPublisher()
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

    func testNewAccountStartsEmpty() {
        let viewModel = IdentityViewModel(profileService: ProfileServiceStub())

        XCTAssertFalse(viewModel.isLoading)
        XCTAssertNil(viewModel.age)
        XCTAssertNil(viewModel.gender)
        XCTAssertNil(viewModel.showMe)
        XCTAssertFalse(viewModel.canContinue)
    }

    func testSavedIdentityFillsTheForm() {
        let service = ProfileServiceStub()
        service.saved = IdentityDetails(age: 21, gender: .woman, showMe: .everyone)

        let viewModel = IdentityViewModel(profileService: service)

        XCTAssertEqual(viewModel.age, 21)
        XCTAssertEqual(viewModel.gender, .woman)
        XCTAssertEqual(viewModel.showMe, .everyone)
        awaitValue(viewModel.$canContinue, equals: true)
    }

    func testContinueNeedsEveryField() {
        let viewModel = IdentityViewModel(profileService: ProfileServiceStub())

        viewModel.age = 19
        viewModel.gender = .nonBinary
        XCTAssertFalse(viewModel.canContinue)

        viewModel.showMe = .everyone
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.age = 17
        awaitValue(viewModel.$canContinue, equals: false)
    }

    func testSaveSendsDetailsAndFinishes() {
        let service = ProfileServiceStub()
        let viewModel = IdentityViewModel(profileService: service)
        viewModel.age = 23
        viewModel.gender = .woman
        viewModel.showMe = .men
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$isFinished, equals: true)
        XCTAssertEqual(service.saveRequests.first, IdentityDetails(age: 23, gender: .woman, showMe: .men))
    }

    func testFailedSaveShowsMessage() {
        let service = ProfileServiceStub()
        service.saveResult = .failure(.offline)
        let viewModel = IdentityViewModel(profileService: service)
        viewModel.age = 23
        viewModel.gender = .woman
        viewModel.showMe = .men
        awaitValue(viewModel.$canContinue, equals: true)

        viewModel.save()

        awaitValue(viewModel.$errorMessage, equals: ProfileError.offline.userMessage)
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
