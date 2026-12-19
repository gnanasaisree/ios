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
    let activeCallSubject = CurrentValueSubject<CallSession?, Never>(nil)
    let messagesSubject = CurrentValueSubject<[String: [Message]], Never>([:])
    let typingSubject = CurrentValueSubject<[String: [User]], Never>([:])
    let uploadProgressSubject = CurrentValueSubject<[String: Double], Never>([:])
    let errorSubject = PassthroughSubject<ChatError, Never>()

    private(set) var activeConversationID: String?

    var currentUserPublisher: AnyPublisher<User?, Never> { currentUserSubject.eraseToAnyPublisher() }
    var connectionStatePublisher: AnyPublisher<ConnectionState, Never> { connectionSubject.eraseToAnyPublisher() }
    var conversationsPublisher: AnyPublisher<[Conversation], Never> { conversationsSubject.eraseToAnyPublisher() }
    var availableUsersPublisher: AnyPublisher<[User], Never> { availableUsersSubject.eraseToAnyPublisher() }
    var activeCallPublisher: AnyPublisher<CallSession?, Never> { activeCallSubject.eraseToAnyPublisher() }
    var errorPublisher: AnyPublisher<ChatError, Never> { errorSubject.eraseToAnyPublisher() }

    func messagesPublisher(for conversationID: String) -> AnyPublisher<[Message], Never> {
        messagesSubject.map { $0[conversationID] ?? [] }.eraseToAnyPublisher()
    }

    func typingPublisher(for conversationID: String) -> AnyPublisher<[User], Never> {
        typingSubject.map { $0[conversationID] ?? [] }.eraseToAnyPublisher()
    }

    func uploadProgressPublisher(for conversationID: String) -> AnyPublisher<Double?, Never> {
        uploadProgressSubject.map { $0[conversationID] }.eraseToAnyPublisher()
    }

    func connect(as user: User) {
        currentUser = user
        currentUserSubject.send(user)
        connectionSubject.send(.connected)
    }

    func disconnect() {
        currentUser = nil
        currentUserSubject.send(nil)
        activeCallSubject.send(nil)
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

    @discardableResult
    func sendAttachment(
        from url: URL,
        caption: String,
        kindOverride: AttachmentKind?,
        durationSeconds: TimeInterval?,
        in conversationID: String
    ) -> AnyPublisher<Message, ChatError> {
        guard connectionSubject.value.isConnected else {
            errorSubject.send(.notConnected)
            return Fail(error: .notConnected).eraseToAnyPublisher()
        }

        do {
            let prepared = try AttachmentPackager.prepare(
                from: url,
                kindOverride: kindOverride,
                durationSeconds: durationSeconds
            )
            defer { try? FileManager.default.removeItem(at: prepared.localFileURL.deletingLastPathComponent()) }

            let sender = currentUser ?? User(displayName: "Tester")
            let attachment = MessageAttachment(
                name: prepared.name,
                kind: prepared.kind,
                sizeBytes: prepared.sizeBytes,
                itemCount: prepared.itemCount,
                chunkCount: 1,
                mimeType: prepared.mimeType,
                storagePath: "conversations/\(conversationID)/attachments/test",
                durationSeconds: prepared.durationSeconds
            )
            let displayText = caption.isEmpty
                ? "\(attachment.defaultCaptionPrefix) \(prepared.name)"
                : caption

            let msg = Message(
                conversationID: conversationID,
                senderID: sender.id,
                senderName: sender.displayName,
                text: displayText,
                status: .sent,
                attachment: attachment
            )

            var map = messagesSubject.value
            var list = map[conversationID] ?? []
            list.append(msg)
            map[conversationID] = list
            messagesSubject.send(map)

            return Just(msg).setFailureType(to: ChatError.self).eraseToAnyPublisher()
        } catch let chatError as ChatError {
            errorSubject.send(chatError)
            return Fail(error: chatError).eraseToAnyPublisher()
        } catch {
            let err = ChatError.fileReadFailed(error.localizedDescription)
            errorSubject.send(err)
            return Fail(error: err).eraseToAnyPublisher()
        }
    }

    func downloadAttachment(_ attachment: MessageAttachment) -> AnyPublisher<URL, ChatError> {
        let localURL = FileManager.default.temporaryDirectory.appendingPathComponent(attachment.name)
        return Just(localURL).setFailureType(to: ChatError.self).eraseToAnyPublisher()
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

    func startCall(in conversation: Conversation, type: CallType) {
        guard let caller = currentUser else { return }
        let call = CallSession(
            id: UUID().uuidString,
            conversationID: conversation.id,
            conversationTitle: conversation.title,
            callerID: caller.id,
            callerName: caller.displayName,
            participantIDs: [caller.id] + conversation.participants.map(\.id),
            type: type,
            status: .ringing,
            startedAt: Date()
        )
        activeCallSubject.send(call)
    }

    func answerCall(_ callID: String) {
        guard var call = activeCallSubject.value, call.id == callID else { return }
        call.status = .active
        call.answeredAt = Date()
        activeCallSubject.send(call)
    }

    func declineCall(_ callID: String) {
        if activeCallSubject.value?.id == callID {
            activeCallSubject.send(nil)
        }
    }

    func endCall(_ callID: String) {
        if activeCallSubject.value?.id == callID {
            activeCallSubject.send(nil)
        }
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

    func testAttachmentPackagerSupportsFilesFoldersPhotosAndVoiceNotes() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("PulseChatTestFixtures-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let service = TestChatServiceStub()
        let user = User(displayName: "Uploader")
        service.connect(as: user)
        let convo = Conversation(title: "Media", participants: [], isGroup: true)
        let roomVM = ChatRoomViewModel(conversation: convo, currentUserID: user.id, chatService: service)

        // 1. Single file
        let fileURL = tempRoot.appendingPathComponent("notes.txt")
        try Data("Hello PulseChat file".utf8).write(to: fileURL)
        roomVM.draftText = "Check this file"
        roomVM.sendAttachment(from: fileURL)
        XCTAssertEqual(roomVM.draftText, "")

        let fileMsgExp = expectation(description: "File attachment message appended")
        roomVM.$messages
            .first(where: { $0.contains(where: { $0.attachment?.name == "notes.txt" && $0.attachment?.kind == .file }) })
            .sink { _ in fileMsgExp.fulfill() }
            .store(in: &cancellables)
        wait(for: [fileMsgExp], timeout: 1.0)

        // 2. Folder -> zipped
        let folderURL = tempRoot.appendingPathComponent("DesignDocs", isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        try Data("Spec 1".utf8).write(to: folderURL.appendingPathComponent("spec.md"))
        try Data("Spec 2".utf8).write(to: folderURL.appendingPathComponent("readme.txt"))
        roomVM.sendAttachment(from: folderURL, kindOverride: .folder)

        let folderMsgExp = expectation(description: "Folder attachment appended as zip")
        roomVM.$messages
            .first(where: {
                $0.contains(where: {
                    $0.attachment?.name == "DesignDocs.zip" &&
                    $0.attachment?.kind == .folder &&
                    $0.attachment?.itemCount == 2
                })
            })
            .sink { _ in folderMsgExp.fulfill() }
            .store(in: &cancellables)
        wait(for: [folderMsgExp], timeout: 2.0)

        // 3. Photo with captionOverride + Voice Note
        let photoURL = tempRoot.appendingPathComponent("photo.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: photoURL)
        roomVM.sendAttachment(from: photoURL, captionOverride: "Sunset shot", kindOverride: .image)

        let audioURL = tempRoot.appendingPathComponent("voice.m4a")
        try Data([0x00, 0x01, 0x02]).write(to: audioURL)
        roomVM.sendAttachment(from: audioURL, kindOverride: .audio, durationSeconds: 12.0)

        let mediaExp = expectation(description: "Photo and voice note appended and media cached")
        roomVM.$messages
            .first(where: { msgs in
                let hasPhoto = msgs.contains { $0.attachment?.kind == .image && $0.text == "Sunset shot" }
                let hasAudio = msgs.contains { $0.attachment?.kind == .audio && $0.attachment?.formattedDuration == "0:12" }
                return hasPhoto && hasAudio
            })
            .sink { _ in mediaExp.fulfill() }
            .store(in: &cancellables)
        wait(for: [mediaExp], timeout: 1.0)
        XCTAssertNotNil(roomVM.cachedMediaURLs["conversations/\(convo.id)/attachments/test"])
    }

    func testAudioAndVideoCallLifecycleInSessionAndRoom() {
        let service = TestChatServiceStub()
        let session = SessionViewModel(chatService: service)
        session.nicknameInput = "Caller"
        session.signIn()

        let peer = User(displayName: "Venky")
        let convo = Conversation(title: "Venky", participants: [peer], isGroup: false)
        let roomVM = ChatRoomViewModel(
            conversation: convo,
            currentUserID: service.currentUser?.id ?? "",
            chatService: service
        )

        let ringingExp = expectation(description: "Video call enters ringing state")
        session.$activeCall
            .first(where: { $0?.type == .video && $0?.status == .ringing })
            .sink { _ in ringingExp.fulfill() }
            .store(in: &cancellables)

        roomVM.startVideoCall()
        wait(for: [ringingExp], timeout: 1.0)

        let activeExp = expectation(description: "Call answered and transitions to active")
        session.$activeCall
            .first(where: { $0?.status == .active })
            .sink { _ in activeExp.fulfill() }
            .store(in: &cancellables)
        session.answerActiveCall()
        wait(for: [activeExp], timeout: 1.0)

        let endedExp = expectation(description: "Call cleared after ending")
        session.$activeCall
            .first(where: { $0 == nil })
            .sink { _ in endedExp.fulfill() }
            .store(in: &cancellables)
        session.endActiveCall()
        wait(for: [endedExp], timeout: 1.0)
    }

    // MARK: - App router

    func testRouterRestoresSavedSessionThenReturnsToSignInOnSignOut() {
        let service = TestChatServiceStub()
        let session = SessionViewModel(chatService: service)
        let router = AppRouter(session: session)
        XCTAssertEqual(router.route, .splash)

        let restored = User(id: "uid-sam", displayName: "Sam")
        router.finishLaunch(.main(restored))
        awaitRoute(router, .main)
        XCTAssertEqual(session.currentUser?.displayName, "Sam")

        session.signOut()
        awaitRoute(router, .signIn)
    }

    func testRouterGoesFromSignInToMainWhenUserSignsIn() {
        let service = TestChatServiceStub()
        let session = SessionViewModel(chatService: service)
        let router = AppRouter(session: session)

        router.finishLaunch(.signIn)
        XCTAssertEqual(router.route, .signIn)

        session.nicknameInput = "Riley"
        session.signIn()
        awaitRoute(router, .main)
    }

    func testRouterSignOutFromOnboardingReturnsToSignIn() {
        let service = TestChatServiceStub()
        let session = SessionViewModel(chatService: service)
        let router = AppRouter(session: session)

        router.finishLaunch(.onboarding(.interests))
        XCTAssertEqual(router.route, .onboarding(.interests))

        router.signOut()
        XCTAssertEqual(router.route, .signIn)
    }

    func testRouterRerunsLaunchCheckAfterSigningInOnS1() {
        let auth = AuthServiceStub()
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: auth)

        router.finishLaunch(.signIn)
        XCTAssertEqual(router.route, .signIn)

        auth.userIDSubject.send("uid-new")
        XCTAssertEqual(router.route, .splash)
    }

    func testRouterLeavesSignInOnSuccessEvenWhenUserIDIsUnchanged() {
        // Firebase still holds the same account, so no new user ID arrives after signing in.
        let auth = AuthServiceStub()
        auth.userIDSubject.send("uid-same")
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: auth)

        router.finishLaunch(.signIn)
        XCTAssertEqual(router.route, .signIn)

        router.signInSucceeded()
        XCTAssertEqual(router.route, .splash)
    }

    func testRouterSendsProfileSetupToMainOnceNicknameIsChosen() {
        let auth = AuthServiceStub()
        auth.userIDSubject.send("uid-new")
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: auth)

        router.finishLaunch(.profileSetup)
        XCTAssertEqual(router.route, .profileSetup)

        session.nicknameInput = "Jordan"
        session.signIn()
        awaitRoute(router, .main)
    }

    func testRouterSignOutAlsoSignsOutOfGoogleAndFirebase() {
        let auth = AuthServiceStub()
        auth.userIDSubject.send("uid-new")
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: auth)
        router.finishLaunch(.main(User(id: "uid-new", displayName: "Sam")))
        awaitRoute(router, .main)

        session.signOut()

        awaitRoute(router, .signIn)
        XCTAssertGreaterThanOrEqual(auth.signOutCount, 1)
        XCTAssertNil(auth.userIDSubject.value)
    }

    func testRouterShowsChooseUsernameThenRerunsLaunchCheck() {
        let auth = AuthServiceStub()
        auth.userIDSubject.send("uid-google")
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: auth)

        router.finishLaunch(.chooseUsername)
        XCTAssertEqual(router.route, .chooseUsername)

        router.usernameChosen()
        XCTAssertEqual(router.route, .splash)
    }

    func testRouterMovesFromIdentityToInterests() {
        let auth = AuthServiceStub()
        auth.userIDSubject.send("uid-new")
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: auth)

        router.finishLaunch(.onboarding(.identity))
        router.identitySaved()
        XCTAssertEqual(router.route, .onboarding(.interests))

        router.onboardingBack()
        XCTAssertEqual(router.route, .onboarding(.identity))
        router.onboardingBack()
        XCTAssertEqual(router.route, .onboarding(.identity), "Back on the first step stays there")
    }

    func testRouterSignOutMarksUserOffline() {
        let presence = PresenceServiceStub()
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: AuthServiceStub(), presenceService: presence)

        router.signOut()

        XCTAssertEqual(presence.offlineCalls, 1)
    }

    func testRouterFinishesOnboardingAfterLocation() {
        let auth = AuthServiceStub()
        auth.userIDSubject.send("uid-new")
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: auth)

        router.finishLaunch(.onboarding(.interests))
        router.locationSaved()
        XCTAssertEqual(router.route, .onboarding(.interests), "Only the location step finishes onboarding")

        router.interestsSaved()
        XCTAssertEqual(router.route, .onboarding(.location))
        router.locationSaved()
        XCTAssertEqual(router.route, .splash, "The launch check runs again and now goes to the app")
    }

    func testRouterMovesFromInterestsToLocationAndBackToIdentity() {
        let auth = AuthServiceStub()
        auth.userIDSubject.send("uid-new")
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: auth)

        router.finishLaunch(.onboarding(.interests))
        router.interestsSaved()
        XCTAssertEqual(router.route, .onboarding(.location))

        router.onboardingBack()
        XCTAssertEqual(router.route, .onboarding(.interests))
        router.onboardingBack()
        XCTAssertEqual(router.route, .onboarding(.identity))

        router.interestsSaved()
        XCTAssertEqual(router.route, .onboarding(.identity), "Only S3 moves on to location")
    }

    func testRouterLeavesChooseUsernameOnSignOut() {
        let auth = AuthServiceStub()
        auth.userIDSubject.send("uid-new")
        let session = SessionViewModel(chatService: TestChatServiceStub())
        let router = AppRouter(session: session, authService: auth)
        router.finishLaunch(.chooseUsername)

        router.signOut()

        XCTAssertEqual(router.route, .signIn)
        XCTAssertNil(auth.userIDSubject.value)
    }

    private func awaitRoute(_ router: AppRouter, _ route: AppRoute) {
        let exp = expectation(description: "Router shows \(route)")
        router.$route
            .first(where: { $0 == route })
            .sink { _ in exp.fulfill() }
            .store(in: &cancellables)
        wait(for: [exp], timeout: 1.0)
    }
}

private extension TestChatServiceStub {
    var connectionStateSubjectValue: ConnectionState {
        connectionSubject.value
    }
}
