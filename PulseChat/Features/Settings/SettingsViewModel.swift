import Combine
import Foundation

/// Drives S12 "Settings": the You rows, the Privacy toggles (saved as soon as they change),
/// the blocked count, and Delete account.
final class SettingsViewModel: ObservableObject {
    @Published private(set) var username = ""
    @Published private(set) var isCampusVerified = false
    @Published private(set) var blockedCount = 0
    @Published private(set) var settings = PrivacySettings()
    @Published private(set) var isLoading = true
    @Published private(set) var isDeleting = false
    /// Set once the account is gone; the view then returns to sign-in.
    @Published private(set) var isAccountDeleted = false
    @Published var errorMessage: String?

    private let profileService: ProfileServiceProtocol
    private let authService: AuthServiceProtocol
    private var saveCancellable: AnyCancellable?
    private var cancellables = Set<AnyCancellable>()

    init(
        profileService: ProfileServiceProtocol,
        authService: AuthServiceProtocol
    ) {
        self.profileService = profileService
        self.authService = authService
    }

    var blockedText: String {
        blockedCount == 0 ? "None" : "\(blockedCount)"
    }

    // MARK: - Load

    /// Runs each time Settings appears, so changes made on the screens it opens show up.
    func load() {
        let profile = profileService.loadMatchProfile()
        let privacy = profileService.loadPrivacySettings()
        let blocked = profileService.loadBlockedPeople()

        Publishers.Zip3(profile, privacy, blocked)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isLoading = false
                    if case .failure(let error) = completion {
                        self.errorMessage = error.userMessage
                    }
                },
                receiveValue: { [weak self] profile, settings, blocked in
                    guard let self else { return }
                    self.username = profile.username
                    self.isCampusVerified = profile.isCampusVerified
                    self.settings = settings
                    self.blockedCount = blocked.count
                    // "My campus only" needs a verified campus; fall back if it was lost.
                    if settings.requestsFrom == .campus && !profile.isCampusVerified {
                        self.update { $0.requestsFrom = .everyone }
                    }
                }
            )
            .store(in: &cancellables)
    }

    // MARK: - Privacy

    func setShowDistance(_ on: Bool) { update { $0.showDistance = on } }
    func setTypingIndicators(_ on: Bool) { update { $0.typingIndicators = on } }
    func setReadReceipts(_ on: Bool) { update { $0.readReceipts = on } }

    func setRequestsFrom(_ value: RequestsFrom) {
        guard value != .campus || isCampusVerified else { return }
        update { $0.requestsFrom = value }
    }

    /// Shows the change at once and saves it. If saving fails, puts the old value back.
    private func update(_ change: (inout PrivacySettings) -> Void) {
        let previous = settings
        var next = settings
        change(&next)
        guard next != previous else { return }
        settings = next
        errorMessage = nil

        saveCancellable = profileService.savePrivacySettings(next)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self, case .failure(let error) = completion else { return }
                    self.settings = previous
                    self.errorMessage = error.userMessage
                },
                receiveValue: { _ in }
            )
    }

    // MARK: - Delete account

    /// Confirm with Google → delete the profile data → delete the Firebase account.
    /// The username stays reserved, so no one else can ever use it.
    func deleteAccount() {
        guard !isDeleting else { return }
        errorMessage = nil
        isDeleting = true
        let profileService = self.profileService
        let authService = self.authService

        authService.reauthenticateWithGoogle()
            .mapError(DeleteError.auth)
            .flatMap { _ in
                profileService.deleteProfileData().mapError(DeleteError.profile)
            }
            .flatMap { _ in
                authService.deleteAccount().mapError(DeleteError.auth)
            }
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isDeleting = false
                    switch completion {
                    case .finished:
                        self.isAccountDeleted = true
                    case .failure(let error):
                        self.errorMessage = error.userMessage
                    }
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }

    private enum DeleteError: Error {
        case auth(AuthFlowError)
        case profile(ProfileError)

        /// Nil when the user closed the Google sheet: no message for that.
        var userMessage: String? {
            switch self {
            case .auth(let error): return error.userMessage
            case .profile(let error): return error.userMessage
            }
        }
    }
}

/// Settings → Match preferences: the private age, "I am", "Show me" (S2) and "Show people within" (S3b).
final class MatchPreferencesViewModel: ObservableObject {
    @Published var age: Int?
    @Published var gender: Gender?
    @Published var showMe: ShowMe?
    /// Index into `MatchDistance.options`. Nil for campus-only users, who have no location.
    @Published var distanceIndex: Double?
    @Published private(set) var isLoading = true
    @Published private(set) var isSaving = false
    @Published private(set) var isSaved = false
    @Published var errorMessage: String?

    let distanceOptions = MatchDistance.options
    private let profileService: ProfileServiceProtocol
    private var savedDistanceKm: Int?
    private var cancellables = Set<AnyCancellable>()

    init(profileService: ProfileServiceProtocol) {
        self.profileService = profileService
        load()
    }

    var canSave: Bool {
        guard let age else { return false }
        return IdentityViewModel.ageRange.contains(age) && gender != nil && showMe != nil && !isSaving
    }

    var distanceKm: Int? {
        distanceIndex.map { index in
            distanceOptions[min(max(Int(index.rounded()), 0), distanceOptions.count - 1)]
        }
    }

    private func load() {
        Publishers.Zip(profileService.loadIdentity(), profileService.loadLocation())
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isLoading = false
                    if case .failure(let error) = completion {
                        self.errorMessage = error.userMessage
                    }
                },
                receiveValue: { [weak self] identity, location in
                    guard let self else { return }
                    self.age = identity?.age
                    self.gender = identity?.gender
                    self.showMe = identity?.showMe
                    self.savedDistanceKm = location.maxDistanceKm
                    self.distanceIndex = location.maxDistanceKm
                        .flatMap { self.distanceOptions.firstIndex(of: $0) }
                        .map(Double.init)
                }
            )
            .store(in: &cancellables)
    }

    func save() {
        guard canSave, let age, let gender, let showMe else { return }
        errorMessage = nil
        isSaving = true

        var work = profileService.saveIdentity(IdentityDetails(age: age, gender: gender, showMe: showMe))
        if let km = distanceKm, km != savedDistanceKm {
            let profileService = self.profileService
            work = work.flatMap { profileService.updateMaxDistance(km) }.eraseToAnyPublisher()
        }

        work
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isSaving = false
                    switch completion {
                    case .finished:
                        self.savedDistanceKm = self.distanceKm
                        self.isSaved = true
                    case .failure(let error):
                        self.errorMessage = error.userMessage
                    }
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }
}

/// Settings → Blocked people: the list, with Unblock.
final class BlockedPeopleViewModel: ObservableObject {
    @Published private(set) var people: [BlockedPerson] = []
    @Published private(set) var isLoading = true
    @Published var errorMessage: String?

    private let profileService: ProfileServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(profileService: ProfileServiceProtocol) {
        self.profileService = profileService
        load()
    }

    private func load() {
        profileService.loadBlockedPeople()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isLoading = false
                    if case .failure(let error) = completion {
                        self.errorMessage = error.userMessage
                    }
                },
                receiveValue: { [weak self] in self?.people = $0 }
            )
            .store(in: &cancellables)
    }

    /// Removes the person from the list at once; puts them back if it fails.
    func unblock(_ person: BlockedPerson) {
        guard let index = people.firstIndex(of: person) else { return }
        people.remove(at: index)
        errorMessage = nil

        profileService.unblock(person.id)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self, case .failure(let error) = completion else { return }
                    self.people.insert(person, at: min(index, self.people.count))
                    self.errorMessage = error.userMessage
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }
}
