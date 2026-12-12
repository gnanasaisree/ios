import Combine
import Foundation

/// Drives an active chat room: message stream, typing indicators, debounced local typing, and send/retry actions.
final class ChatRoomViewModel: ObservableObject {
    @Published var draftText: String = ""
    @Published private(set) var messages: [Message] = []
    @Published private(set) var typingUsers: [User] = []
    @Published private(set) var connectionState: ConnectionState = .disconnected
    @Published private(set) var canSend: Bool = false
    @Published var errorBannerMessage: String?

    let conversation: Conversation
    let currentUserID: String

    private let chatService: ChatServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(conversation: Conversation, currentUserID: String, chatService: ChatServiceProtocol) {
        self.conversation = conversation
        self.currentUserID = currentUserID
        self.chatService = chatService
        bindPipelines()
    }

    private func bindPipelines() {
        chatService.connectionStatePublisher
            .receive(on: DispatchQueue.main)
            .assign(to: &$connectionState)

        chatService.messagesPublisher(for: conversation.id)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] updatedMessages in
                self?.messages = updatedMessages
            }
            .store(in: &cancellables)

        chatService.typingPublisher(for: conversation.id)
            .receive(on: DispatchQueue.main)
            .assign(to: &$typingUsers)

        $draftText
            .map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .removeDuplicates()
            .assign(to: &$canSend)

        // Debounced local typing detection via Combine
        let activeTyping = $draftText
            .map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .removeDuplicates()

        activeTyping
            .sink { [weak self] isTyping in
                guard let self else { return }
                self.chatService.setLocalTyping(isTyping, in: self.conversation.id)
            }
            .store(in: &cancellables)

        $draftText
            .debounce(for: .seconds(2.0), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.chatService.setLocalTyping(false, in: self.conversation.id)
            }
            .store(in: &cancellables)

        chatService.errorPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] error in
                self?.errorBannerMessage = error.localizedDescription
            }
            .store(in: &cancellables)
    }

    var typingBannerText: String? {
        guard !typingUsers.isEmpty else { return nil }
        if typingUsers.count == 1 {
            return "\(typingUsers[0].displayName) is typing..."
        }
        return "\(typingUsers.map(\.displayName).joined(separator: ", ")) are typing..."
    }

    func onAppear() {
        chatService.setActiveConversation(conversation.id)
    }

    func onDisappear() {
        chatService.setLocalTyping(false, in: conversation.id)
        chatService.setActiveConversation(nil)
    }

    func send() {
        let text = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draftText = ""
        errorBannerMessage = nil

        chatService.sendMessage(text, in: conversation.id)
            .sink(
                receiveCompletion: { _ in },
                receiveValue: { _ in }
            )
            .store(in: &cancellables)
    }

    func retry(_ message: Message) {
        errorBannerMessage = nil
        chatService.retryMessage(message.id, in: conversation.id)
    }

    func dismissError() {
        errorBannerMessage = nil
    }

    func reconnectNow() {
        chatService.reconnectNow()
    }

    func isOutgoing(_ message: Message) -> Bool {
        message.senderID == currentUserID
    }
}
