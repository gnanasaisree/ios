import Combine
import XCTest
@testable import PulseChat

/// Test-only in-memory stub implementing ChatServiceProtocol for ViewModel unit tests.
private final class TestChatServiceStub: ChatServiceProtocol {
    private(set) var currentUser: User?

    let currentUserSubject = CurrentValueSubject<User?, Never>(nil)
    let connectionSubject = CurrentValueSubject<ConnectionState, Never>(.disconnected)
    let conversationsSubject = CurrentValueSubject<[Conversation], Never>([])
    let availableUsersSubject = CurrentValueSubject<[User], Never>([])
    let messagesSubject = CurrentValueSubject<[String: [Message]], Never>([:])
    let typingSubject = CurrentValueSubject<[String: [User]], Never>([:])
    let errorSubject = PassthroughSubject<ChatError, Never>()

    private(set) var activeConversationID: String?

    var currentUserPublisher: AnyPublisher<User?, Never> { currentUserSubject.eraseToAnyPublisher() }
    var connectionStatePublisher: AnyPublisher<ConnectionState, Never> { connectionSubject.eraseToAnyPublisher() }
    var conversationsPublisher: AnyPublisher<[Conversation], Never> { conversationsSubject.eraseToAnyPublisher() }
    var availableUsersPublisher: AnyPublisher<[User], Never> { availableUsersSubject.eraseToAnyPublisher() }
    var errorPublisher: AnyPublisher<ChatError, Never> { errorSubject.eraseToAnyPublisher() }

    func messagesPublisher(for conversationID: String) -> AnyPublisher<[Message], Never> {
        messagesSubject.map { $0[conversationID] ?? [] }.eraseToAnyPublisher()
    }

    func typingPublisher(for conversationID: String) -> AnyPublisher<[User], Never> {
        typingSubject.map { $0[conversationID] ?? [] }.eraseToAnyPublisher()
    }

    func connect(as user: User) {
        currentUser = user
        currentUserSubject.send(user)
        connectionSubject.send(.connected)
    }

    func disconnect() {
        currentUser = nil
        currentUserSubject.send(nil)
        connectionSubject.send(.disconnected)
    }

    func reconnectNow() {
        if currentUser != nil {
            connectionSubject.send(.connected)
        }
    }

    @discardableResult
    func sendMessage(_ text: String, in conversationID: String) -> AnyPublisher<Message, ChatError> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorSubject.send(.emptyMessage)
            return Fail(error: .emptyMessage).eraseToAnyPublisher()
        }

        let sender = currentUser ?? User(displayName: "Tester")
        let isConnected = connectionSubject.value.isConnected
        let msg = Message(
            conversationID: conversationID,
            senderID: sender.id,
            senderName: sender.displayName,
            text: trimmed,
            status: isConnected ? .sent : .failed
        )

        var map = messagesSubject.value
        var list = map[conversationID] ?? []
        list.append(msg)
        map[conversationID] = list
        messagesSubject.send(map)

        if !isConnected {
            errorSubject.send(.notConnected)
            return Fail(error: .notConnected).eraseToAnyPublisher()
        }

        return Just(msg).setFailureType(to: ChatError.self).eraseToAnyPublisher()
    }

    func retryMessage(_ messageID: String, in conversationID: String) {
        guard connectionSubject.value.isConnected else {
            errorSubject.send(.notConnected)
            return
        }
        var map = messagesSubject.value
        guard var list = map[conversationID],
              let idx = list.firstIndex(where: { $0.id == messageID }) else {
            return
        }
        list[idx].status = .sent
        map[conversationID] = list
        messagesSubject.send(map)
    }

    func markConversationAsRead(_ conversationID: String) {
        var list = conversationsSubject.value
        if let idx = list.firstIndex(where: { $0.id == conversationID }) {
            list[idx].unreadCount = 0
            conversationsSubject.send(list)
        }
    }

    func setActiveConversation(_ conversationID: String?) {
        activeConversationID = conversationID
        if let conversationID {
            markConversationAsRead(conversationID)
        }
    }

    func setLocalTyping(_ isTyping: Bool, in conversationID: String) {
        _ = (isTyping, conversationID)
    }

    func createConversation(title: String, participants: [User], isGroup: Bool) -> Conversation {
        let convo = Conversation(title: title, participants: participants, isGroup: isGroup)
        var list = conversationsSubject.value
        list.insert(convo, at: 0)
        conversationsSubject.send(list)
        return convo
    }
}

final class PulseChatTests: XCTestCase {
    private var cancellables: Set<AnyCancellable>!

    override func setUp() {
        super.setUp()
        cancellables = []
    }

    override func tearDown() {
        cancellables = nil
        super.tearDown()
    }

    func testSessionSignInValidatesNicknameAndConnects() {
        let service = TestChatServiceStub()
        let session = SessionViewModel(chatService: service)

        XCTAssertFalse(session.canContinue)
        session.nicknameInput = "A"
        XCTAssertFalse(session.canContinue)

        session.nicknameInput = "Alex"
        XCTAssertTrue(session.canContinue)

        let signedInExp = expectation(description: "Session updates currentUser")
        session.$currentUser
            .first(where: { $0?.displayName == "Alex" })
            .sink { _ in signedInExp.fulfill() }
            .store(in: &cancellables)

        session.signIn()
        wait(for: [signedInExp], timeout: 1.0)
        XCTAssertEqual(service.connectionStateSubjectValue, .connected)
    }

    func testConversationListFiltersSearchAndUnread() {
        let service = TestChatServiceStub()
        service.connect(as: User(displayName: "Tester"))

        let convo1 = Conversation(title: "Engineering Sync", participants: [], unreadCount: 3, isGroup: true)
        let convo2 = Conversation(title: "Design Review", participants: [], unreadCount: 0, isGroup: true)
        service.conversationsSubject.send([convo1, convo2])

        let listVM = ConversationListViewModel(chatService: service)

        let loadedExp = expectation(description: "Conversations populated")
        listVM.$conversations
            .first(where: { $0.count == 2 })
            .sink { _ in loadedExp.fulfill() }
            .store(in: &cancellables)
        wait(for: [loadedExp], timeout: 1.0)

        XCTAssertEqual(listVM.totalUnreadCount, 3)

        let unreadExp = expectation(description: "Unread filter shows only unread conversation")
        listVM.$conversations
            .first(where: { $0.count == 1 && $0.first?.id == convo1.id })
            .sink { _ in unreadExp.fulfill() }
            .store(in: &cancellables)
        listVM.showUnreadOnly = true
        wait(for: [unreadExp], timeout: 1.0)

        listVM.showUnreadOnly = false
        let searchExp = expectation(description: "Search filters by title")
        listVM.$conversations
            .first(where: { $0.count == 1 && $0.first?.id == convo2.id })
            .sink { _ in searchExp.fulfill() }
            .store(in: &cancellables)
        listVM.searchQuery = "Design"
        wait(for: [searchExp], timeout: 1.0)
    }

    func testChatRoomViewModelSendsRetriesAndClearsUnread() {
        let service = TestChatServiceStub()
        let user = User(displayName: "RoomTester")
        service.connect(as: user)

        let convo = Conversation(title: "General", participants: [], unreadCount: 2, isGroup: true)
        service.conversationsSubject.send([convo])

        let roomVM = ChatRoomViewModel(conversation: convo, currentUserID: user.id, chatService: service)
        roomVM.onAppear()

        let readClearedExp = expectation(description: "Unread count cleared on appear")
        service.conversationsPublisher
            .first(where: { $0.first?.unreadCount == 0 })
            .sink { _ in readClearedExp.fulfill() }
            .store(in: &cancellables)
        wait(for: [readClearedExp], timeout: 1.0)

        // Simulate offline send -> failed -> reconnect -> retry
        service.connectionSubject.send(.disconnected)
        roomVM.draftText = "Offline test"
        roomVM.send()

        let failedExp = expectation(description: "Offline message recorded as failed")
        roomVM.$messages
            .first(where: { $0.contains(where: { $0.text == "Offline test" && $0.status == .failed }) })
            .sink { _ in failedExp.fulfill() }
            .store(in: &cancellables)
        wait(for: [failedExp], timeout: 1.0)

        guard let failedMsg = roomVM.messages.first(where: { $0.status == .failed }) else {
            return XCTFail("Expected failed message")
        }

        service.reconnectNow()
        let retriedExp = expectation(description: "Retried message marked sent")
        roomVM.$messages
            .first(where: { $0.contains(where: { $0.id == failedMsg.id && $0.status == .sent }) })
            .sink { _ in retriedExp.fulfill() }
            .store(in: &cancellables)
        roomVM.retry(failedMsg)
        wait(for: [retriedExp], timeout: 1.0)

        roomVM.onDisappear()
    }
}

private extension TestChatServiceStub {
    var connectionStateSubjectValue: ConnectionState {
        connectionSubject.value
    }
}
