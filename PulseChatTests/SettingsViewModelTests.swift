import Combine
import XCTest
@testable import PulseChat

final class SettingsViewModelTests: XCTestCase {
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        cancellables = []
    }

    override func tearDown() {
        cancellables = nil
        super.tearDown()
    }

    // MARK: - Settings

    func testLoadFillsTheRows() {
        let profile = ProfileServiceStub()
        profile.privacySettings = PrivacySettings(showDistance: false, typingIndicators: true, readReceipts: true, requestsFrom: .everyone)
        profile.blockedPeople = [BlockedPerson(id: "u1", username: "sam_99")]
        let viewModel = SettingsViewModel(profileService: profile, authService: AuthServiceStub())

        viewModel.load()

        awaitValue(viewModel.$isLoading, equals: false)
        XCTAssertEqual(viewModel.username, "night.owl")
        XCTAssertFalse(viewModel.settings.showDistance)
        XCTAssertTrue(viewModel.settings.readReceipts)
        XCTAssertEqual(viewModel.blockedText, "1")
    }

    func testDefaultsMatchTheDesign() {
        let settings = PrivacySettings()
        XCTAssertTrue(settings.showDistance)
        XCTAssertTrue(settings.typingIndicators)
        XCTAssertFalse(settings.readReceipts, "Read receipts are off by default")
        XCTAssertEqual(settings.requestsFrom, .everyone)
    }

    func testToggleSavesAtOnce() {
        let profile = ProfileServiceStub()
        let viewModel = loadedViewModel(profile: profile)

        viewModel.setReadReceipts(true)

        XCTAssertTrue(viewModel.settings.readReceipts)
        XCTAssertEqual(profile.privacySaveRequests.last?.readReceipts, true)
    }

    func testFailedSavePutsTheOldValueBack() {
        let profile = ProfileServiceStub()
        profile.savePrivacyResult = .failure(.offline)
        let viewModel = loadedViewModel(profile: profile)

        viewModel.setTypingIndicators(false)

        awaitValue(viewModel.$errorMessage, equals: ProfileError.offline.userMessage)
        XCTAssertTrue(viewModel.settings.typingIndicators)
    }

    func testCampusOnlyRequestsNeedAVerifiedCampus() {
        let profile = ProfileServiceStub()
        let viewModel = loadedViewModel(profile: profile)

        viewModel.setRequestsFrom(.campus)

        XCTAssertEqual(viewModel.settings.requestsFrom, .everyone)
        XCTAssertTrue(profile.privacySaveRequests.isEmpty)
    }

    // MARK: - Delete account

    func testDeleteConfirmsThenDeletesDataThenAccount() {
        let profile = ProfileServiceStub()
        let auth = AuthServiceStub()
        let viewModel = SettingsViewModel(profileService: profile, authService: auth)

        viewModel.deleteAccount()

        awaitValue(viewModel.$isAccountDeleted, equals: true)
        XCTAssertEqual(profile.deleteCalls, 1)
        XCTAssertEqual(auth.deleteAccountCalls, 1)
    }

    func testClosingGoogleDeletesNothingAndShowsNoMessage() {
        let profile = ProfileServiceStub()
        let auth = AuthServiceStub()
        auth.reauthResult = .failure(.cancelled)
        let viewModel = SettingsViewModel(profileService: profile, authService: auth)

        viewModel.deleteAccount()

        awaitValue(viewModel.$isDeleting, equals: false)
        XCTAssertEqual(profile.deleteCalls, 0)
        XCTAssertEqual(auth.deleteAccountCalls, 0)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertFalse(viewModel.isAccountDeleted)
    }

    func testWrongGoogleAccountShowsMessage() {
        let profile = ProfileServiceStub()
        let auth = AuthServiceStub()
        auth.reauthResult = .failure(.wrongAccount)
        let viewModel = SettingsViewModel(profileService: profile, authService: auth)

        viewModel.deleteAccount()

        awaitValue(viewModel.$errorMessage, equals: AuthFlowError.wrongAccount.userMessage)
        XCTAssertEqual(profile.deleteCalls, 0)
    }

    func testFailedDataDeleteKeepsTheAccount() {
        let profile = ProfileServiceStub()
        profile.deleteResult = .failure(.offline)
        let auth = AuthServiceStub()
        let viewModel = SettingsViewModel(profileService: profile, authService: auth)

        viewModel.deleteAccount()

        awaitValue(viewModel.$errorMessage, equals: ProfileError.offline.userMessage)
        XCTAssertEqual(auth.deleteAccountCalls, 0)
        XCTAssertFalse(viewModel.isAccountDeleted)
    }

    // MARK: - Match preferences

    func testPreferencesLoadAndSaveDistance() {
        let profile = ProfileServiceStub()
        profile.saved = IdentityDetails(age: 24, gender: .woman, showMe: .everyone)
        profile.savedLocation = SavedLocation(maxDistanceKm: 10, isCampusVerified: false)
        let viewModel = MatchPreferencesViewModel(profileService: profile)
        awaitValue(viewModel.$isLoading, equals: false)
        XCTAssertEqual(viewModel.age, 24)
        XCTAssertEqual(viewModel.distanceKm, 10)

        viewModel.distanceIndex = 3
        viewModel.save()

        awaitValue(viewModel.$isSaved, equals: true)
        XCTAssertEqual(profile.saveRequests.last, IdentityDetails(age: 24, gender: .woman, showMe: .everyone))
        XCTAssertEqual(profile.distanceUpdates, [50])
    }

    func testCampusOnlyUsersHaveNoDistance() {
        let profile = ProfileServiceStub()
        profile.saved = IdentityDetails(age: 30, gender: .man, showMe: .women)
        let viewModel = MatchPreferencesViewModel(profileService: profile)
        awaitValue(viewModel.$isLoading, equals: false)

        XCTAssertNil(viewModel.distanceKm)
        viewModel.save()

        awaitValue(viewModel.$isSaved, equals: true)
        XCTAssertTrue(profile.distanceUpdates.isEmpty)
    }

    // MARK: - Blocked people

    func testUnblockRemovesThePerson() {
        let profile = ProfileServiceStub()
        let person = BlockedPerson(id: "u1", username: "sam_99")
        profile.blockedPeople = [person]
        let viewModel = BlockedPeopleViewModel(profileService: profile)
        awaitValue(viewModel.$isLoading, equals: false)

        viewModel.unblock(person)

        XCTAssertTrue(viewModel.people.isEmpty)
        XCTAssertEqual(profile.unblockRequests, ["u1"])
    }

    func testFailedUnblockPutsThePersonBack() {
        let profile = ProfileServiceStub()
        let person = BlockedPerson(id: "u1", username: "sam_99")
        profile.blockedPeople = [person]
        profile.unblockResult = .failure(.offline)
        let viewModel = BlockedPeopleViewModel(profileService: profile)
        awaitValue(viewModel.$isLoading, equals: false)

        viewModel.unblock(person)

        awaitValue(viewModel.$people, equals: [person])
        XCTAssertEqual(viewModel.errorMessage, ProfileError.offline.userMessage)
    }

    // MARK: - Helpers

    private func loadedViewModel(profile: ProfileServiceStub) -> SettingsViewModel {
        let viewModel = SettingsViewModel(profileService: profile, authService: AuthServiceStub())
        viewModel.load()
        awaitValue(viewModel.$isLoading, equals: false)
        return viewModel
    }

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
