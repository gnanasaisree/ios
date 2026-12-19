import Combine
import Foundation

/// Drives "Finish setting up": a new Google account picks a unique username and a password,
/// so it can also sign in with the username or email. Asks only for what the account lacks.
final class AccountSetupViewModel: ObservableObject {
    typealias UsernameStatus = CreateAccountViewModel.UsernameStatus

    @Published var username: String = ""
    @Published var password: String = ""
    @Published var confirmPassword: String = ""
    @Published var isPasswordVisible = false
    @Published private(set) var usernameStatus: UsernameStatus = .empty
    @Published private(set) var canContinue = false
    @Published private(set) var isSaving = false
    @Published private(set) var isFinished = false
    @Published var errorMessage: String?

    let needs: AccountSetupNeeds
    let email: String

    private let authService: AuthServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(
        authService: AuthServiceProtocol,
        needs: AccountSetupNeeds,
        debounce: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(400)
    ) {
        self.authService = authService
        self.needs = needs
        self.email = authService.currentUserEmail ?? ""

        // Start from the account's name when it makes a valid username, e.g. "sai.sree".
        if needs.needsUsername, let name = authService.currentUserDisplayName {
            let suggestion = FirebaseAuthService.normalizedUsername(name.replacingOccurrences(of: " ", with: "."))
            if FirebaseAuthService.isValidUsername(suggestion) {
                username = suggestion
            }
        }

        let normalized = $username
            .map(FirebaseAuthService.normalizedUsername)
            .removeDuplicates()
            .share()

        normalized
            .map { name -> UsernameStatus in
                if name.isEmpty { return .empty }
                return FirebaseAuthService.isValidUsername(name) ? .checking : .invalid
            }
            .assign(to: &$usernameStatus)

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

        Publishers.CombineLatest3($usernameStatus, $password, $confirmPassword)
            .map { status, password, confirm in
                let usernameOK = !needs.needsUsername || status == .available || status == .unknown
                let passwordOK = !needs.needsPassword
                    || (password.count >= FirebaseAuthService.minimumPasswordLength && password == confirm)
                return usernameOK && passwordOK
            }
            .removeDuplicates()
            .assign(to: &$canContinue)
    }

    var usernameHint: String? {
        CreateAccountViewModel.usernameHint(for: usernameStatus)
    }

    var passwordHint: String? {
        CreateAccountViewModel.passwordHint(password: password, confirm: confirmPassword)
    }

    func save() {
        guard canContinue, !isSaving else { return }
        errorMessage = nil
        isSaving = true

        authService.completeAccountSetup(
            username: needs.needsUsername ? username : nil,
            password: needs.needsPassword ? password : nil
        )
        .receive(on: DispatchQueue.main)
        .sink(
            receiveCompletion: { [weak self] completion in
                guard let self else { return }
                self.isSaving = false
                switch completion {
                case .finished:
                    self.isFinished = true
                case .failure(let error):
                    if error == .usernameTaken { self.usernameStatus = .taken }
                    self.errorMessage = error.userMessage
                }
            },
            receiveValue: { _ in }
        )
        .store(in: &cancellables)
    }
}
