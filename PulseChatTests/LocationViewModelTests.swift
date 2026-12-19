import Combine
import XCTest
@testable import PulseChat

/// Test-only location service: permission and the next fix are set by the test.
final class LocationServiceStub: LocationServiceProtocol {
    let permissionSubject: CurrentValueSubject<LocationPermission, Never>
    var geohashResult: Result<String, LocationError> = .success("tdr1v")
    private(set) var permissionRequests = 0

    init(permission: LocationPermission = .notDetermined) {
        permissionSubject = CurrentValueSubject(permission)
    }

    var permissionPublisher: AnyPublisher<LocationPermission, Never> {
        permissionSubject.eraseToAnyPublisher()
    }

    func requestPermission() {
        permissionRequests += 1
    }

    func currentGeohash() -> AnyPublisher<String, LocationError> {
        geohashResult.publisher.eraseToAnyPublisher()
    }
}

final class LocationViewModelTests: XCTestCase {
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        cancellables = []
    }

    override func tearDown() {
        cancellables = nil
        super.tearDown()
    }

    // MARK: - Geohash

    func testGeohashMatchesKnownValues() {
        XCTAssertEqual(Geohash.encode(latitude: 57.64911, longitude: 10.40744, precision: 11), "u4pruydqqvj")
        XCTAssertEqual(Geohash.encode(latitude: 57.64911, longitude: 10.40744), "u4pru")
        XCTAssertEqual(Geohash.encode(latitude: 42.6, longitude: -5.6), "ezs42")
    }

    func testStoredGeohashIsFiveGeohashCharacters() {
        XCTAssertTrue(Geohash.isValidStored("tdr1v"))
        XCTAssertFalse(Geohash.isValidStored("tdr1"))
        XCTAssertFalse(Geohash.isValidStored("tdr1vx"))
        XCTAssertFalse(Geohash.isValidStored("tdr1a"), "'a' isn't a geohash character")
    }

    // MARK: - Distance slider

    func testDistanceStartsAtTenKilometres() {
        let viewModel = makeViewModel(permission: .allowed)

        XCTAssertEqual(viewModel.distanceKm, MatchDistance.defaultKm)
        XCTAssertEqual(viewModel.distanceText, "10 km")
    }

    func testSliderSnapsToTheOptions() {
        let viewModel = makeViewModel(permission: .allowed)

        viewModel.distanceIndex = 0
        XCTAssertEqual(viewModel.distanceKm, 5)
        viewModel.distanceIndex = 2.4
        XCTAssertEqual(viewModel.distanceKm, 25)
        viewModel.distanceIndex = 3
        XCTAssertEqual(viewModel.distanceKm, 50)
        viewModel.distanceIndex = 9
        XCTAssertEqual(viewModel.distanceKm, 50, "Out of range stays on the last option")
    }

    func testSavedDistanceFillsTheSlider() {
        let profile = ProfileServiceStub()
        profile.savedLocation = SavedLocation(maxDistanceKm: 25, isCampusVerified: false)

        let viewModel = makeViewModel(permission: .allowed, profile: profile)

        XCTAssertEqual(viewModel.distanceKm, 25)
        XCTAssertFalse(viewModel.isLoading)
    }

    func testSliderShowsOnlyWhenLocationIsAllowed() {
        let location = LocationServiceStub(permission: .notDetermined)
        let viewModel = LocationViewModel(profileService: ProfileServiceStub(), locationService: location)
        awaitValue(viewModel.$permission, equals: .notDetermined)
        XCTAssertFalse(viewModel.showsDistance)

        location.permissionSubject.send(.allowed)
        awaitValue(viewModel.$permission, equals: .allowed)
        XCTAssertTrue(viewModel.showsDistance)

        location.permissionSubject.send(.denied)
        awaitValue(viewModel.$permission, equals: .denied)
        XCTAssertFalse(viewModel.showsDistance)
    }

    // MARK: - Permission

    func testAllowLocationAsksForPermission() {
        let location = LocationServiceStub()
        let viewModel = LocationViewModel(profileService: ProfileServiceStub(), locationService: location)

        viewModel.allowLocation()

        XCTAssertEqual(location.permissionRequests, 1)
    }

    // MARK: - Finish

    func testFinishSavesGeohashAndDistance() {
        let profile = ProfileServiceStub()
        let viewModel = makeViewModel(permission: .allowed, profile: profile)
        viewModel.distanceIndex = 2

        viewModel.finish()

        awaitValue(viewModel.$isFinished, equals: true)
        XCTAssertEqual(profile.locationSaveRequests, [LocationChoice(geohash: "tdr1v", maxDistanceKm: 25)])
    }

    func testFinishDoesNothingWithoutPermission() {
        let profile = ProfileServiceStub()
        let viewModel = makeViewModel(permission: .denied, profile: profile)

        viewModel.finish()

        XCTAssertTrue(profile.locationSaveRequests.isEmpty)
        XCTAssertFalse(viewModel.isSaving)
    }

    func testNoLocationFixShowsMessageAndSavesNothing() {
        let profile = ProfileServiceStub()
        let location = LocationServiceStub(permission: .allowed)
        location.geohashResult = .failure(.unavailable)
        let viewModel = LocationViewModel(profileService: profile, locationService: location)
        awaitValue(viewModel.$permission, equals: .allowed)

        viewModel.finish()

        awaitValue(viewModel.$errorMessage, equals: LocationError.unavailable.userMessage)
        XCTAssertTrue(profile.locationSaveRequests.isEmpty)
        XCTAssertFalse(viewModel.isFinished)
    }

    func testFailedSaveShowsMessage() {
        let profile = ProfileServiceStub()
        profile.saveLocationResult = .failure(.offline)
        let viewModel = makeViewModel(permission: .allowed, profile: profile)

        viewModel.finish()

        awaitValue(viewModel.$errorMessage, equals: ProfileError.offline.userMessage)
        XCTAssertFalse(viewModel.isFinished)
    }

    // MARK: - Denied

    func testDeniedWithoutCampusCanOnlyOpenSettings() {
        let viewModel = makeViewModel(permission: .denied)

        XCTAssertTrue(viewModel.canOpenSettings)
        XCTAssertFalse(viewModel.canUseCampusOnly)
    }

    func testRestrictedCantOpenSettings() {
        let viewModel = makeViewModel(permission: .restricted)

        XCTAssertFalse(viewModel.canOpenSettings)
    }

    func testDeniedWithVerifiedCampusCanFinishCampusOnly() {
        let profile = ProfileServiceStub()
        profile.savedLocation = SavedLocation(maxDistanceKm: nil, isCampusVerified: true)
        let viewModel = makeViewModel(permission: .denied, profile: profile)
        XCTAssertTrue(viewModel.canUseCampusOnly)

        viewModel.continueWithCampusOnly()

        awaitValue(viewModel.$isFinished, equals: true)
        XCTAssertEqual(profile.locationSaveRequests, [.campusOnly()])
    }

    func testCampusOnlyIsNotOfferedWhenLocationIsAllowed() {
        let profile = ProfileServiceStub()
        profile.savedLocation = SavedLocation(maxDistanceKm: nil, isCampusVerified: true)
        let viewModel = makeViewModel(permission: .allowed, profile: profile)

        viewModel.continueWithCampusOnly()

        XCTAssertFalse(viewModel.canUseCampusOnly)
        XCTAssertTrue(profile.locationSaveRequests.isEmpty)
    }

    // MARK: - Helpers

    private func makeViewModel(
        permission: LocationPermission,
        profile: ProfileServiceStub = ProfileServiceStub()
    ) -> LocationViewModel {
        let viewModel = LocationViewModel(
            profileService: profile,
            locationService: LocationServiceStub(permission: permission)
        )
        awaitValue(viewModel.$permission, equals: permission)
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
