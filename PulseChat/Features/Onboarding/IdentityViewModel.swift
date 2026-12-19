import Combine
import Foundation

/// Drives S2 "Your identity": a public handle (checked live, reserved on Continue),
/// and private age, "I am" and "Show me" for matching.
final class IdentityViewModel: ObservableObject {
    enum HandleStatus: Equatable {
        case empty
        case invalid
        case checking
        case available
        case taken
        case unknown
    }

    static let ageRange = 18...99

    @Published var handle: String = ""
    @Published var age: Int?
    @Published var gender: Gender?
    @Published var showMe: ShowMe?
    @Published private(set) var handleStatus: HandleStatus = .empty
    @Published private(set) var canContinue = false
    @Published private(set) var isLoading = true
    @Published private(set) var isSaving = false
    @Published private(set) var isFinished = false
    @Published var errorMessage: String?

    private let profileService: ProfileServiceProtocol
    private let makeHandle: () -> String
    private var cancellables = Set<AnyCancellable>()

    init(
        profileService: ProfileServiceProtocol,
        debounce: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(400),
        makeHandle: @escaping () -> String = Handle.generate
    ) {
        self.profileService = profileService
        self.makeHandle = makeHandle

        let trimmed = $handle
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .removeDuplicates()
            .share()

        // Immediate feedback for empty or badly formed handles.
        trimmed
            .map { handle -> HandleStatus in
                if handle.isEmpty { return .empty }
                return Handle.isValid(handle) ? .checking : .invalid
            }
            .assign(to: &$handleStatus)

        // Uniqueness check once typing pauses.
        trimmed
            .debounce(for: debounce, scheduler: DispatchQueue.main)
            .filter(Handle.isValid)
            .map { [profileService] handle in
                profileService.isHandleAvailable(handle)
                    .map { $0 ? HandleStatus.available : .taken }
                    .replaceError(with: .unknown)
            }
            .switchToLatest()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.handleStatus == .checking else { return }
                self.handleStatus = status
            }
            .store(in: &cancellables)

        Publishers.CombineLatest4($handleStatus, $age, $gender, $showMe)
            .map { status, age, gender, showMe in
                let handleOK = status == .available || status == .unknown
                let ageOK = age.map(Self.ageRange.contains) ?? false
                return handleOK && ageOK && gender != nil && showMe != nil
            }
            .removeDuplicates()
            .assign(to: &$canContinue)

        load()
    }

    var handleHint: String {
        switch handleStatus {
        case .empty: return "Pick a handle, or tap shuffle."
        case .invalid: return ProfileError.invalidHandle.userMessage
        case .checking: return "Checking…"
        case .available: return "Available. The only name anyone will ever see."
        case .taken: return "Taken. Tap shuffle for a new one."
        case .unknown: return "The only name anyone will ever see."
        }
    }

    /// Opens the form with what was saved before; a new account starts with a random handle.
    private func load() {
        profileService.loadIdentity()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    if case .failure = completion, self.handle.isEmpty {
                        self.handle = self.makeHandle()
                    }
                    self.isLoading = false
                },
                receiveValue: { [weak self] saved in
                    guard let self else { return }
                    if let saved {
                        self.handle = saved.handle
                        self.age = saved.age
                        self.gender = saved.gender
                        self.showMe = saved.showMe
                    } else {
                        self.handle = self.makeHandle()
                    }
                }
            )
            .store(in: &cancellables)
    }

    func shuffle() {
        handle = makeHandle()
    }

    func save() {
        guard canContinue, !isSaving, let age, let gender, let showMe else { return }
        errorMessage = nil
        isSaving = true

        let identity = IdentityDetails(
            handle: handle.trimmingCharacters(in: .whitespacesAndNewlines),
            age: age,
            gender: gender,
            showMe: showMe
        )

        profileService.saveIdentity(identity)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isSaving = false
                    switch completion {
                    case .finished:
                        self.isFinished = true
                    case .failure(let error):
                        if error == .handleTaken { self.handleStatus = .taken }
                        self.errorMessage = error.userMessage
                    }
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }
}
