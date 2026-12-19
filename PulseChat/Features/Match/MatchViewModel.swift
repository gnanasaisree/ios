import Combine
import Foundation

/// Nearby or My campus on the Match tab.
enum MatchMode: String, CaseIterable, Hashable {
    case nearby
    case campus

    var title: String {
        switch self {
        case .nearby: return "Nearby"
        case .campus: return "My campus"
        }
    }
}

/// Drives S4 "Match": the mode switch, the online count within the user's distance,
/// the "You show up as" card and Start. While the tab is open it sends a presence heartbeat
/// and refreshes the count every `PresenceTiming.refreshInterval` seconds.
final class MatchViewModel: ObservableObject {
    enum OnlineState: Equatable {
        case loading
        case count(Int)
        /// Campus-only users, or location turned off with nothing saved.
        case needsLocation
        case unavailable
    }

    @Published var mode: MatchMode = .nearby
    @Published private(set) var profile: MatchProfile?
    @Published private(set) var onlineState: OnlineState = .loading
    @Published private(set) var isLoading = true
    @Published var isShowingStartNotice = false
    @Published var errorMessage: String?

    private let profileService: ProfileServiceProtocol
    private let presenceService: PresenceServiceProtocol
    private let locationService: LocationServiceProtocol
    private let refreshInterval: TimeInterval

    private var permission: LocationPermission = .notDetermined
    /// The cell used for presence and counting: a fresh fix if location is on, else the one saved in S3b.
    private var geohash: String?
    private var hasCheckedLocation = false
    private var timer: AnyCancellable?
    private var refreshCancellable: AnyCancellable?
    private var cancellables = Set<AnyCancellable>()

    init(
        profileService: ProfileServiceProtocol,
        presenceService: PresenceServiceProtocol,
        locationService: LocationServiceProtocol,
        refreshInterval: TimeInterval = PresenceTiming.refreshInterval
    ) {
        self.profileService = profileService
        self.presenceService = presenceService
        self.locationService = locationService
        self.refreshInterval = refreshInterval

        locationService.permissionPublisher
            .sink { [weak self] in self?.permission = $0 }
            .store(in: &cancellables)
    }

    // MARK: - Display

    /// My campus stays off until the campus email is verified.
    var isCampusAvailable: Bool {
        profile?.isCampusVerified ?? false
    }

    var distanceKm: Int {
        profile?.maxDistanceKm ?? MatchDistance.defaultKm
    }

    var onlineText: String {
        switch onlineState {
        case .loading:
            return "Looking for minds nearby…"
        case .count(0):
            return "No one else nearby right now"
        case .count(1):
            return "1 mind online nearby"
        case .count(let count):
            return "\(count.formatted()) minds online nearby"
        case .needsLocation:
            return "Turn on location to see who's nearby"
        case .unavailable:
            return "Couldn't check who's online"
        }
    }

    /// The green "online" dot shows only next to a real count.
    var showsOnlineDot: Bool {
        if case .count(let count) = onlineState { return count > 0 }
        return false
    }

    var campusHint: String? {
        isCampusAvailable ? nil : "Verify your college email in Settings to unlock My campus."
    }

    var icebreakerPrompt: String? {
        profile?.icebreaker.flatMap { IcebreakerPrompt.with(id: $0.promptID)?.text }
    }

    // MARK: - Lifecycle

    /// The tab is on screen and the app is active: (re)load the profile, so edits made in Settings
    /// show up, then heartbeat and count on a timer.
    func appear() {
        loadProfile()
        timer = Timer.publish(every: refreshInterval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.refresh() }
    }

    /// Left the tab or the app went to the background: stop the timer. The heartbeat then lapses on its own.
    func disappear() {
        timer = nil
        refreshCancellable = nil
    }

    /// S5 (Searching) isn't built yet.
    func start() {
        isShowingStartNotice = true
    }

    // MARK: - Refresh

    func refresh() {
        guard mode == .nearby else { return }
        guard let geohash else {
            onlineState = .needsLocation
            return
        }
        let presence = presenceService
        let km = distanceKm

        refreshCancellable = presence.heartbeat(geohash: geohash)
            .flatMap { presence.countOnline(near: geohash, withinKm: km) }
            // The count includes this user's own heartbeat.
            .map { max($0 - 1, 0) }
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self, case .failure = completion else { return }
                    // Keep showing the last count if there was one.
                    if case .count = self.onlineState { return }
                    self.onlineState = .unavailable
                },
                receiveValue: { [weak self] count in
                    self?.onlineState = .count(count)
                }
            )
    }

    private func loadProfile() {
        profileService.loadMatchProfile()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isLoading = false
                    if case .failure(let error) = completion {
                        self.errorMessage = error.userMessage
                        self.onlineState = .unavailable
                    }
                },
                receiveValue: { [weak self] profile in
                    guard let self else { return }
                    self.profile = profile
                    // Keep a fresh fix from this session; otherwise use the saved cell.
                    if !self.hasCheckedLocation || self.geohash == nil {
                        self.geohash = profile.geohash
                    }
                    self.refreshLocationThenCount()
                }
            )
            .store(in: &cancellables)
    }

    /// Once per launch of the tab: if location is on, take a fresh fix so a user who moved is counted
    /// where they are now, and save it if the cell changed. Falls back to the saved cell.
    private func refreshLocationThenCount() {
        guard !hasCheckedLocation, permission == .allowed else {
            refresh()
            return
        }
        hasCheckedLocation = true

        locationService.currentGeohash()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    if case .failure = completion { self?.refresh() }
                },
                receiveValue: { [weak self] fresh in
                    guard let self else { return }
                    if fresh != self.geohash {
                        self.geohash = fresh
                        self.profile?.geohash = fresh
                        self.profileService.updateGeohash(fresh)
                            .sink(receiveCompletion: { _ in }, receiveValue: { _ in })
                            .store(in: &self.cancellables)
                    }
                    self.refresh()
                }
            )
            .store(in: &cancellables)
    }
}
