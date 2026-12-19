import Combine
import Foundation

/// Drives "Create account": username (checked live), email, password and confirmation.
final class CreateAccountViewModel: ObservableObject {
    enum UsernameStatus: Equatable {
        case empty
        case invalid
        case checking
        case available
        case taken
        case unknown
    }

    @Published var username: String = ""
    @Published var email: String = ""
    @Published var password: String = ""
    @Published var confirmPassword: String = ""
    @Published var isPasswordVisible = false
    @Published private(set) var usernameStatus: UsernameStatus = .empty
    @Published private(set) var canCreate = false
    @Published private(set) var isCreating = false
    @Published var errorMessage: String?

    private let authService: AuthServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(authService: AuthServiceProtocol, debounce: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(400)) {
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

        Publishers.CombineLatest4($usernameStatus, $email, $password, $confirmPassword)
            .map { status, email, password, confirm in
                let usernameOK = status == .available || status == .unknown
                let emailOK = FirebaseAuthService.emailDomain(
                    of: email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                ) != nil
                let passwordOK = password.count >= FirebaseAuthService.minimumPasswordLength && password == confirm
                return usernameOK && emailOK && passwordOK
            }
            .removeDuplicates()
            .assign(to: &$canCreate)
    }

    var usernameHint: String? {
        Self.usernameHint(for: usernameStatus)
    }

    var passwordHint: String? {
        Self.passwordHint(password: password, confirm: confirmPassword)
    }

    static func usernameHint(for status: UsernameStatus) -> String? {
        switch status {
        case .empty: return "3 to 20 characters: lowercase letters, numbers, dots and underscores."
        case .invalid: return AuthFlowError.invalidUsername.userMessage
        case .checking: return "Checking…"
        case .available: return "Available"
        case .taken: return AuthFlowError.usernameTaken.userMessage
        case .unknown: return nil
        }
    }

    static func passwordHint(password: String, confirm confirmPassword: String) -> String? {
        if !password.isEmpty && password.count < FirebaseAuthService.minimumPasswordLength {
            return AuthFlowError.weakPassword.userMessage
        }
        if !confirmPassword.isEmpty && password != confirmPassword {
            return AuthFlowError.passwordsDontMatch.userMessage
        }
        return nil
    }

    func createAccount() {
        guard canCreate, !isCreating else { return }
        errorMessage = nil
        isCreating = true

        authService.createAccount(username: username, email: email, password: password)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    self?.isCreating = false
                    if case .failure(let error) = completion {
                        if error == .usernameTaken {
                            self?.usernameStatus = .taken
                        }
                        self?.errorMessage = error.userMessage
                    }
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }
}
