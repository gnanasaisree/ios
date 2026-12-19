import Combine
import Foundation

/// Drives "Verify your email", shown after Create account until the user taps the link in the email.
/// Google accounts never see it, because Google has already verified the address.
final class VerifyEmailViewModel: ObservableObject {
    @Published private(set) var isChecking = false
    @Published private(set) var isVerified = false
    @Published private(set) var resendCooldown = 0
    @Published private(set) var message: String?
    @Published private(set) var isError = false

    let email: String

    private let authService: AuthServiceProtocol
    private let cooldownSeconds: Int
    private var cancellables = Set<AnyCancellable>()
    private var timer: AnyCancellable?

    init(authService: AuthServiceProtocol, cooldownSeconds: Int = 60) {
        self.authService = authService
        self.cooldownSeconds = cooldownSeconds
        self.email = authService.currentUserEmail ?? "your email"
        // The first email went out when the account was created.
        startCooldown()
    }

    var canResend: Bool {
        resendCooldown == 0 && !isChecking
    }

    /// "I've verified": asks Firebase again. Also runs quietly when the app comes back to the foreground.
    func checkVerified(quietly: Bool = false) {
        guard !isChecking, !isVerified else { return }
        isChecking = !quietly
        if !quietly { message = nil }

        authService.refreshEmailVerified()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    guard let self else { return }
                    self.isChecking = false
                    if case .failure(let error) = completion, !quietly {
                        self.show(error.userMessage ?? "Something went wrong. Please try again.", isError: true)
                    }
                },
                receiveValue: { [weak self] verified in
                    guard let self else { return }
                    if verified {
                        self.isVerified = true
                    } else if !quietly {
                        self.show("Not verified yet. Tap the link in the email, then try again.", isError: true)
                    }
                }
            )
            .store(in: &cancellables)
    }

    func resend() {
        guard canResend else { return }
        message = nil
        startCooldown()

        authService.sendEmailVerification()
            .receive(on: DispatchQueue.main)
            .sink(
                receiveCompletion: { [weak self] completion in
                    if case .failure(let error) = completion {
                        self?.show(error.userMessage ?? "Couldn't send the email. Please try again.", isError: true)
                    }
                },
                receiveValue: { [weak self] in
                    self?.show("Sent. Check your inbox and spam folder.", isError: false)
                }
            )
            .store(in: &cancellables)
    }

    private func show(_ text: String, isError: Bool) {
        message = text
        self.isError = isError
    }

    private func startCooldown() {
        resendCooldown = cooldownSeconds
        guard cooldownSeconds > 0 else { return }
        timer = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                guard let self else { return }
                self.resendCooldown = max(0, self.resendCooldown - 1)
                if self.resendCooldown == 0 { self.timer = nil }
            }
    }
}
