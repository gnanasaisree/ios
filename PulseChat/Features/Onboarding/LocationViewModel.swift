import Combine
import Foundation

/// Drives S3b "Location" (onboarding 3 of 3): ask for approximate location, pick how far away
/// matches may be, then finish onboarding. If location is denied, a verified campus user can
/// finish with My campus only.
final class LocationViewModel: ObservableObject {
    @Published private(set) var permission: LocationPermission = .notDetermined
    /// Index into `MatchDistance.options`, so the slider snaps to 5 · 10 · 25 · 50 km.
    @Published var distanceIndex: Double
    @Published private(set) var isCampusVerified = false
    @Published private(set) var isLoading = true
    @Published private(set) var isSaving = false
    @Published private(set) var isFinished = false
    @Published var errorMessage: String?

    let distanceOptions = MatchDistance.options

    private let profileService: ProfileServiceProtocol
    private let locationService: LocationServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(profileService: ProfileServiceProtocol, locationService: LocationServiceProtocol) {
        self.profileService = profileService
        self.locationService = locationService
        self.distanceIndex = Double(Self.index(of: MatchDistance.defaultKm))

        locationService.permissionPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] permission in
                self?.permission = permission
                if permission == .allowed {
                    self?.errorMessage = nil
                }
            }
            .store(in: &cancellables)

        load()
    }

    /// The distance the slider is on, in km.
    var distanceKm: Int {
        let index = min(max(Int(distanceIndex.rounded()), 0), distanceOptions.count - 1)
        return distanceOptions[index]
    }

    var distanceText: String {
        "\(distanceKm) km"
    }

    /// The slider shows only once location is allowed: without a location there's nothing to measure from.
    var showsDistance: Bool {
        permission == .allowed
    }

    /// "Continue with My campus only" when location is off but the campus email is verified.
    var canUseCampusOnly: Bool {
        (permission == .denied || permission == .restricted) && isCampusVerified
    }

    /// Denied can be changed in the Settings app; restricted can't.
    var canOpenSettings: Bool {
        permission == .denied
    }

    func allowLocation() {
        errorMessage = nil
        locationService.requestPermission()
    }

    /// Location allowed: read the approximate location once, then save it with the distance.
    func finish() {
        guard permission == .allowed, !isSaving else { return }
        errorMessage = nil
        isSaving = true
        let distance = distanceKm
        let profileService = self.profileService

        locationService.currentGeohash()
            .mapError { ProfileErrorOrLocation.location($0) }
            .flatMap { hash in
                profileService.saveLocation(LocationChoice(geohash: hash, maxDistanceKm: distance))
                    .mapError { ProfileErrorOrLocation.profile($0) }
            }
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    self?.saveCompleted(completion)
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }

    /// Location off, campus verified: finish with My campus only.
    func continueWithCampusOnly() {
        guard canUseCampusOnly, !isSaving else { return }
        errorMessage = nil
        isSaving = true

        profileService.saveLocation(.campusOnly())
            .mapError { ProfileErrorOrLocation.profile($0) }
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    self?.saveCompleted(completion)
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }

    // MARK: - Helpers

    private enum ProfileErrorOrLocation: Error {
        case profile(ProfileError)
        case location(LocationError)

        var userMessage: String {
            switch self {
            case .profile(let error): return error.userMessage
            case .location(let error): return error.userMessage
            }
        }
    }

    private func saveCompleted(_ completion: Subscribers.Completion<ProfileErrorOrLocation>) {
        isSaving = false
        switch completion {
        case .finished:
            isFinished = true
        case .failure(let error):
            errorMessage = error.userMessage
        }
    }

    /// Opens with the distance saved before, if any.
    private func load() {
        profileService.loadLocation()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] _ in
                    self?.isLoading = false
                },
                receiveValue: { [weak self] saved in
                    guard let self else { return }
                    self.isCampusVerified = saved.isCampusVerified
                    if let km = saved.maxDistanceKm {
                        self.distanceIndex = Double(Self.index(of: km))
                    }
                }
            )
            .store(in: &cancellables)
    }

    private static func index(of km: Int) -> Int {
        MatchDistance.options.firstIndex(of: km)
            ?? MatchDistance.options.firstIndex(of: MatchDistance.defaultKm)
            ?? 0
    }
}
