import Combine
import Foundation

/// Drives S1: Continue with Google, the only way to sign in.
/// When sign-in succeeds the screen calls back to `AppRouter`, which re-runs the launch check.
final class SignInViewModel: ObservableObject {
    @Published private(set) var isSigningInWithGoogle = false
    @Published var errorMessage: String?
    /// Set when a sign-in succeeds, so the screen can move on even if the Firebase user ID didn't change.
    @Published private(set) var didSignIn = false

    private let authService: AuthServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(authService: AuthServiceProtocol) {
        self.authService = authService

        authService.linkSignInErrorPublisher
            .sink { [weak self] error in
                self?.errorMessage = error.userMessage
            }
            .store(in: &cancellables)
    }

    var isBusy: Bool {
        isSigningInWithGoogle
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
}
