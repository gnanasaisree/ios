import Combine
import Foundation

/// Abstraction for a real-time chat & call transport powered by Combine publishers.
protocol ChatServiceProtocol: AnyObject {
    var currentUser: User? { get }
    var currentUserPublisher: AnyPublisher<User?, Never> { get }
    var connectionStatePublisher: AnyPublisher<ConnectionState, Never> { get }
    var conversationsPublisher: AnyPublisher<[Conversation], Never> { get }
    var availableUsersPublisher: AnyPublisher<[User], Never> { get }
    var activeCallPublisher: AnyPublisher<CallSession?, Never> { get }
    var errorPublisher: AnyPublisher<ChatError, Never> { get }

    func messagesPublisher(for conversationID: String) -> AnyPublisher<[Message], Never>
    func typingPublisher(for conversationID: String) -> AnyPublisher<[User], Never>
    func uploadProgressPublisher(for conversationID: String) -> AnyPublisher<Double?, Never>

    func connect(as user: User)
    func disconnect()
    func reconnectNow()

    @discardableResult
    func sendMessage(_ text: String, in conversationID: String) -> AnyPublisher<Message, ChatError>

    @discardableResult
    func sendAttachment(
        from url: URL,
        caption: String,
        kindOverride: AttachmentKind?,
        durationSeconds: TimeInterval?,
        in conversationID: String
    ) -> AnyPublisher<Message, ChatError>

    func downloadAttachment(_ attachment: MessageAttachment) -> AnyPublisher<URL, ChatError>
    func retryMessage(_ messageID: String, in conversationID: String)
    func markConversationAsRead(_ conversationID: String)
    func setActiveConversation(_ conversationID: String?)
    func setLocalTyping(_ isTyping: Bool, in conversationID: String)
    func createConversation(title: String, participants: [User], isGroup: Bool) -> Conversation

    // MARK: - Calls
    func startCall(in conversation: Conversation, type: CallType)
    func answerCall(_ callID: String)
    func declineCall(_ callID: String)
    func endCall(_ callID: String)
}
