import Combine
import Foundation

/// Drives S1: Google sign-in, email-or-username + password, and "Forgot password?".
/// Once Firebase reports a signed-in user, `AppRouter` moves on; this view model doesn't route.
final class SignInViewModel: ObservableObject {
    enum ResetState: Equatable {
        case editing
        case sending
        case sent
    }

    // Sign-in form
    @Published var identifier: String = ""
    @Published var password: String = ""
    @Published var isPasswordVisible = false
    @Published private(set) var canContinue = false
    @Published private(set) var isSigningIn = false
    @Published private(set) var isSigningInWithGoogle = false
    @Published var errorMessage: String?
    /// Set when a sign-in succeeds, so the screen can move on even if the Firebase user ID didn't change.
    @Published private(set) var didSignIn = false

    // Forgot password sheet
    @Published var resetIdentifier: String = ""
    @Published private(set) var resetState: ResetState = .editing
    @Published var resetErrorMessage: String?

    private let authService: AuthServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(authService: AuthServiceProtocol) {
        self.authService = authService

        Publishers.CombineLatest($identifier, $password)
            .map { identifier, password in
                !identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
            }
            .removeDuplicates()
            .assign(to: &$canContinue)

        authService.linkSignInErrorPublisher
            .sink { [weak self] error in
                self?.errorMessage = error.userMessage
            }
            .store(in: &cancellables)

        if let pending = authService.takePendingError() {
            errorMessage = pending.userMessage
        }
    }

    var isBusy: Bool {
        isSigningIn || isSigningInWithGoogle
    }

    func signIn() {
        guard canContinue, !isBusy else { return }
        errorMessage = nil
        isSigningIn = true

        authService.signIn(identifier: identifier, password: password)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    self?.isSigningIn = false
                    switch completion {
                    case .finished:
                        self?.didSignIn = true
                    case .failure(let error):
                        self?.errorMessage = error.userMessage
                        self?.password = ""
                    }
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }

    func signInWithGoogle() {
        guard !isBusy else { return }
        errorMessage = nil
        isSigningInWithGoogle = true

        authService.signInWithGoogle()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    self?.isSigningInWithGoogle = false
                    switch completion {
                    case .finished:
                        self?.didSignIn = true
                    case .failure(let error):
                        self?.errorMessage = error.userMessage
                    }
                },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }

    // MARK: - Forgot password

    /// Opening the sheet starts from whatever was typed in the sign-in field.
    func prepareReset() {
        resetIdentifier = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        resetState = .editing
        resetErrorMessage = nil
    }

    var canSendReset: Bool {
        resetState != .sending && !resetIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func sendReset() {
        guard canSendReset else { return }
        resetErrorMessage = nil
        resetState = .sending

        authService.sendPasswordReset(identifier: resetIdentifier)
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    if case .failure(let error) = completion {
                        self?.resetState = .editing
                        self?.resetErrorMessage = error.userMessage
                    }
                },
                receiveValue: { [weak self] in
                    self?.resetState = .sent
                }
            )
            .store(in: &cancellables)
    }
}
