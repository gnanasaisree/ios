import Combine
import Foundation

/// Drives "Choose a username", shown once right after Google sign-in.
/// The username is unique and is the user's only, public name. It can't be changed later.
final class AccountSetupViewModel: ObservableObject {
    enum UsernameStatus: Equatable {
        case empty
        case invalid
        case checking
        case available
        case taken
        case unknown
    }

    @Published var username: String = ""
    @Published private(set) var usernameStatus: UsernameStatus = .empty
    @Published private(set) var canContinue = false
    @Published private(set) var isSaving = false
    @Published private(set) var isFinished = false
    @Published var errorMessage: String?

    private let authService: AuthServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    /// Starts empty on purpose: never suggest a name from the Google account, which is the user's real name.
    init(
        authService: AuthServiceProtocol,
        debounce: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(400)
    ) {
        self.authService = authService

        let normalized = $username
            .map(FirebaseAuthService.normalizedUsername)
            .removeDuplicates()
            .share()

        // Immediate feedback for empty or badly formed names.
        normalized
            .map { name -> UsernameStatus in
                if name.isEmpty { return .empty }
                return FirebaseAuthService.isValidUsername(name) ? .checking : .invalid
            }
            .assign(to: &$usernameStatus)

        // Availability check once typing pauses.
        normalized
            .debounce(for: debounce, scheduler: DispatchQueue.main)
            .filter(FirebaseAuthService.isValidUsername)
            .map { [authService] name in
                authService.isUsernameAvailable(name)
                    .map { $0 ? UsernameStatus.available : .taken }
                    .replaceError(with: .unknown)
            }
            .switchToLatest()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.usernameStatus == .checking else { return }
                self.usernameStatus = status
            }
            .store(in: &cancellables)

        // `.unknown` (the check failed, e.g. offline) may still continue: claiming checks again.
        $usernameStatus
            .map { $0 == .available || $0 == .unknown }
            .removeDuplicates()
            .assign(to: &$canContinue)
    }

    var usernameHint: String {
        Self.usernameHint(for: usernameStatus)
    }

    static func usernameHint(for status: UsernameStatus) -> String {
        switch status {
        case .empty: return "3 to 20 characters: lowercase letters, numbers, dots and underscores."
        case .invalid: return AuthFlowError.invalidUsername.userMessage ?? ""
        case .checking: return "Checking…"
        case .available: return "Available. The only name anyone will ever see."
        case .taken: return AuthFlowError.usernameTaken.userMessage ?? ""
        case .unknown: return "The only name anyone will ever see. You can't change it later."
        }
    }

    func save() {
        guard canContinue, !isSaving else { return }
        errorMessage = nil
        isSaving = true

        authService.claimUsername(username)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isSaving = false
                    switch completion {
                    case .finished:
                        self.isFinished = true
                    case .failure(let error):
                        switch error {
                        case .usernameTaken:
                            self.usernameStatus = .taken
                        case .alreadyHasUsername(let existing) where !existing.isEmpty:
                            // An earlier try saved a different name. Show the name the account really has.
                            self.username = existing
                        default:
                            break
                        }
                        self.errorMessage = error.userMessage
                    }
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }
}
