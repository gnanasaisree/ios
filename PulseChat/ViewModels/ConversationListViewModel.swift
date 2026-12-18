import Combine
import Foundation

/// Drives the conversation list screen using Combine pipelines for filtering, unread counts, user directory, and connection state.
final class ConversationListViewModel: ObservableObject {
    @Published var searchQuery: String = ""
    @Published var showUnreadOnly: Bool = false

    @Published private(set) var conversations: [Conversation] = []
    @Published private(set) var availableUsers: [User] = []
    @Published private(set) var totalUnreadCount: Int = 0
    @Published private(set) var connectionState: ConnectionState = .disconnected

    private let chatService: ChatServiceProtocol
    private var cancellables = Set<AnyCancellable>()

    init(chatService: ChatServiceProtocol) {
        self.chatService = chatService
        bindPipelines()
    }

    private func bindPipelines() {
        chatService.connectionStatePublisher
            .receive(on: DispatchQueue.main)
            .assign(to: &$connectionState)

        chatService.availableUsersPublisher
            .receive(on: DispatchQueue.main)
            .assign(to: &$availableUsers)

        let queryPublisher = $searchQuery
            .debounce(for: .milliseconds(120), scheduler: DispatchQueue.main)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .prepend("")
            .removeDuplicates()

        Publishers.CombineLatest3(
            chatService.conversationsPublisher,
            queryPublisher,
            $showUnreadOnly
        )
        .map { conversations, query, unreadOnly in
            conversations.filter { convo in
                let matchesUnread = !unreadOnly || convo.unreadCount > 0
                let matchesQuery = query.isEmpty
                    || convo.title.lowercased().contains(query)
                    || (convo.lastMessage?.text.lowercased().contains(query) ?? false)
                    || convo.participants.contains { $0.displayName.lowercased().contains(query) }
                return matchesUnread && matchesQuery
            }
        }
        .receive(on: DispatchQueue.main)
        .assign(to: &$conversations)

        chatService.conversationsPublisher
            .map { $0.reduce(0) { $0 + $1.unreadCount } }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .assign(to: &$totalUnreadCount)
    }

    func reconnectNow() {
        chatService.reconnectNow()
    }

    func markAsRead(_ conversation: Conversation) {
        chatService.markConversationAsRead(conversation.id)
    }

    func createConversation(title: String, participants: [User], isGroup: Bool) -> Conversation {
        chatService.createConversation(title: title, participants: participants, isGroup: isGroup)
    }

    func startCall(in conversation: Conversation, type: CallType) {
        chatService.startCall(in: conversation, type: type)
    }
}
