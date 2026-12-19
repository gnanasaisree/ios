import Combine
import Foundation

/// Manages user onboarding/login state, active call signaling, and Firebase connection lifecycle.
final class SessionViewModel: ObservableObject {
    @Published var nicknameInput: String = ""
    @Published var selectedColorHex: String = User.paletteHexes[0]
    @Published private(set) var currentUser: User?
    @Published private(set) var canContinue: Bool = false
    @Published private(set) var isSigningIn: Bool = false
    @Published var activeCall: CallSession?
    @Published var authErrorMessage: String?

    let chatService: ChatServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(chatService: ChatServiceProtocol) {
        self.chatService = chatService

        $nicknameInput
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 }
            .removeDuplicates()
            .assign(to: &$canContinue)

        chatService.currentUserPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] user in
                self?.currentUser = user
                if user != nil {
                    self?.isSigningIn = false
                    self?.authErrorMessage = nil
                }
            }
            .store(in: &cancellables)

        chatService.activeCallPublisher
            .receive(on: DispatchQueue.main)
            .assign(to: &$activeCall)

        chatService.errorPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] error in
                if case .authenticationFailed = error {
                    self?.isSigningIn = false
                    self?.authErrorMessage = error.localizedDescription
                }
            }
            .store(in: &cancellables)
    }

    var previewInitials: String {
        let trimmed = nicknameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "ME" }
        return User(displayName: trimmed).initials
    }

    func signIn() {
        let trimmed = nicknameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }

        authErrorMessage = nil
        isSigningIn = true

        let draftUser = User(
            displayName: trimmed,
            avatarColorHex: selectedColorHex,
            isOnline: true
        )
        chatService.connect(as: draftUser)
    }

    /// Reconnects a user who is already signed in with Firebase, using their saved profile (used at launch).
    func restoreSession(as user: User) {
        authErrorMessage = nil
        isSigningIn = true
        chatService.connect(as: user)
    }

    func signOut() {
        chatService.disconnect()
        currentUser = nil
        activeCall = nil
        isSigningIn = false
    }

    func answerActiveCall() {
        guard let call = activeCall else { return }
        chatService.answerCall(call.id)
    }

    func declineActiveCall() {
        guard let call = activeCall else { return }
        chatService.declineCall(call.id)
    }

    func endActiveCall() {
        guard let call = activeCall else { return }
        chatService.endCall(call.id)
    }
}
