import Combine
import XCTest
@testable import PulseChat

/// Test-only presence service with a scripted count.
final class PresenceServiceStub: PresenceServiceProtocol {
    var countResult: Result<Int, PresenceError> = .success(1)
    var heartbeatResult: Result<Void, PresenceError> = .success(())
    private(set) var heartbeats: [String] = []
    private(set) var countRequests: [(geohash: String, km: Int)] = []
    private(set) var offlineCalls = 0

    func heartbeat(geohash: String) -> AnyPublisher<Void, PresenceError> {
        heartbeats.append(geohash)
        return heartbeatResult.publisher.eraseToAnyPublisher()
    }

    func countOnline(near geohash: String, withinKm km: Int) -> AnyPublisher<Int, PresenceError> {
        countRequests.append((geohash, km))
        return countResult.publisher.eraseToAnyPublisher()
    }

    func goOffline() {
        offlineCalls += 1
    }
}

final class MatchViewModelTests: XCTestCase {
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        cancellables = []
    }

    override func tearDown() {
        cancellables = nil
        super.tearDown()
    }

    // MARK: - Geohash cells

    func testBoundsContainTheEncodedPoint() throws {
        let box = try XCTUnwrap(Geohash.bounds(of: "ezs42"))
        XCTAssertEqual((box.latitude.lowerBound + box.latitude.upperBound) / 2, 42.605, accuracy: 0.001)
        XCTAssertEqual((box.longitude.lowerBound + box.longitude.upperBound) / 2, -5.603, accuracy: 0.001)
        XCTAssertNil(Geohash.bounds(of: "ezs4a"))
    }

    func testCellsAroundAreASquareOfUniqueNeighbours() {
        let three = Geohash.cells(around: "tdr1v", precision: 5, rings: 1)
        XCTAssertEqual(three.count, 9)
        XCTAssertEqual(Set(three).count, 9)
        XCTAssertTrue(three.contains("tdr1v"))
        XCTAssertTrue(three.allSatisfy { $0.count == 5 })

        let five = Geohash.cells(around: "tdr1v", precision: 5, rings: 2)
        XCTAssertEqual(five.count, 25)
        XCTAssertTrue(Set(three).isSubset(of: Set(five)))
    }

    func testCellsUseTheShorterPrefixForWideDistances() {
        let area = NearbyArea.cells(around: "tdr1v", withinKm: 50)
        XCTAssertEqual(area.precision, 4)
        XCTAssertEqual(area.cells.count, 25)
        XCTAssertTrue(area.cells.contains("tdr1"))
    }

    func testEveryDistanceStaysUnderTheFirestoreInLimit() {
        for km in MatchDistance.options {
            XCTAssertLessThanOrEqual(NearbyArea.cells(around: "tdr1v", withinKm: km).cells.count, 30)
        }
    }

    // MARK: - Online count

    func testCountExcludesYourself() {
        let presence = PresenceServiceStub()
        presence.countResult = .success(1285)
        let viewModel = makeViewModel(presence: presence)

        viewModel.appear()

        awaitValue(viewModel.$onlineState, equals: .count(1284))
        XCTAssertEqual(viewModel.onlineText, "\(1284.formatted()) minds online nearby")
        XCTAssertTrue(viewModel.showsOnlineDot)
        XCTAssertEqual(presence.heartbeats, ["tdr1v"])
        XCTAssertEqual(presence.countRequests.first?.km, 10)
        viewModel.disappear()
    }

    func testCountUsesTheSavedDistance() {
        let profile = ProfileServiceStub()
        profile.matchProfile.maxDistanceKm = 25
        let presence = PresenceServiceStub()
        let viewModel = makeViewModel(profile: profile, presence: presence)

        viewModel.appear()

        awaitValue(viewModel.$onlineState, equals: .count(0))
        XCTAssertEqual(presence.countRequests.first?.km, 25)
        XCTAssertEqual(viewModel.onlineText, "No one else nearby right now")
        XCTAssertFalse(viewModel.showsOnlineDot)
        viewModel.disappear()
    }

    func testOnlyYouOnlineShowsSingular() {
        let presence = PresenceServiceStub()
        presence.countResult = .success(2)
        let viewModel = makeViewModel(presence: presence)

        viewModel.appear()

        awaitValue(viewModel.$onlineState, equals: .count(1))
        XCTAssertEqual(viewModel.onlineText, "1 mind online nearby")
        viewModel.disappear()
    }

    func testNoSavedLocationAsksForLocation() {
        let profile = ProfileServiceStub()
        profile.matchProfile.geohash = nil
        let presence = PresenceServiceStub()
        let viewModel = makeViewModel(profile: profile, presence: presence)

        viewModel.appear()

        awaitValue(viewModel.$onlineState, equals: .needsLocation)
        XCTAssertTrue(presence.heartbeats.isEmpty)
        viewModel.disappear()
    }

    func testFailedCountShowsUnavailable() {
        let presence = PresenceServiceStub()
        presence.countResult = .failure(.offline)
        let viewModel = makeViewModel(presence: presence)

        viewModel.appear()

        awaitValue(viewModel.$onlineState, equals: .unavailable)
        viewModel.disappear()
    }

    func testFailedRefreshKeepsTheLastCount() {
        let presence = PresenceServiceStub()
        presence.countResult = .success(5)
        let viewModel = makeViewModel(presence: presence)
        viewModel.appear()
        awaitValue(viewModel.$onlineState, equals: .count(4))

        presence.countResult = .failure(.offline)
        viewModel.refresh()

        let settled = expectation(description: "refresh settles")
        DispatchQueue.main.async { settled.fulfill() }
        wait(for: [settled], timeout: 1)
        XCTAssertEqual(viewModel.onlineState, .count(4))
        viewModel.disappear()
    }

    // MARK: - Location

    func testFreshLocationReplacesTheSavedCell() {
        let profile = ProfileServiceStub()
        let presence = PresenceServiceStub()
        let location = LocationServiceStub(permission: .allowed)
        location.geohashResult = .success("tdr1y")
        let viewModel = MatchViewModel(profileService: profile, presenceService: presence, locationService: location)

        viewModel.appear()

        awaitValue(viewModel.$onlineState, equals: .count(0))
        XCTAssertEqual(presence.heartbeats, ["tdr1y"])
        XCTAssertEqual(profile.geohashUpdates, ["tdr1y"])
        viewModel.disappear()
    }

    func testSameCellIsNotSavedAgain() {
        let profile = ProfileServiceStub()
        let location = LocationServiceStub(permission: .allowed)
        location.geohashResult = .success("tdr1v")
        let viewModel = MatchViewModel(profileService: profile, presenceService: PresenceServiceStub(), locationService: location)

        viewModel.appear()

        awaitValue(viewModel.$onlineState, equals: .count(0))
        XCTAssertTrue(profile.geohashUpdates.isEmpty)
        viewModel.disappear()
    }

    // MARK: - Card, campus and Start

    func testCardShowsUsernameAndIcebreaker() {
        let profile = ProfileServiceStub()
        profile.matchProfile.icebreaker = InterestsDetails(interests: ["Music"], promptID: "on_repeat", answer: "Aeroplane")
        let viewModel = makeViewModel(profile: profile)

        viewModel.appear()

        awaitValue(viewModel.$isLoading, equals: false)
        XCTAssertEqual(viewModel.profile?.username, "night.owl")
        XCTAssertEqual(viewModel.icebreakerPrompt, "The song I have on repeat…")
        viewModel.disappear()
    }

    func testCampusIsLockedUntilVerified() {
        let viewModel = makeViewModel()
        viewModel.appear()
        awaitValue(viewModel.$isLoading, equals: false)

        XCTAssertFalse(viewModel.isCampusAvailable)
        XCTAssertNotNil(viewModel.campusHint)
        viewModel.disappear()
    }

    func testStartShowsComingNextNotice() {
        let viewModel = makeViewModel()

        viewModel.start()

        XCTAssertTrue(viewModel.isShowingStartNotice)
    }

    // MARK: - Helpers

    private func makeViewModel(
        profile: ProfileServiceStub = ProfileServiceStub(),
        presence: PresenceServiceStub = PresenceServiceStub()
    ) -> MatchViewModel {
        MatchViewModel(
            profileService: profile,
            presenceService: presence,
            locationService: LocationServiceStub(permission: .denied)
        )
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
