import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import Network

/// Live Firebase real-time chat transport powered by Cloud Firestore,
/// Firebase Anonymous Auth, NWPathMonitor, and Combine publishers.
final class FirebaseChatService: ChatServiceProtocol {
    private(set) var currentUser: User?

    private let db: Firestore
    private let currentUserSubject = CurrentValueSubject<User?, Never>(nil)
    private let connectionSubject = CurrentValueSubject<ConnectionState, Never>(.disconnected)
    private let conversationsSubject = CurrentValueSubject<[Conversation], Never>([])
    private let availableUsersSubject = CurrentValueSubject<[User], Never>([])
    private let messagesSubject = CurrentValueSubject<[String: [Message]], Never>([:])
    private let typingSubject = CurrentValueSubject<[String: [User]], Never>([:])
    private let errorSubject = PassthroughSubject<ChatError, Never>()

    private var activeConversationID: String?
    private var conversationsListener: ListenerRegistration?
    private var usersListener: ListenerRegistration?
    private var messageListeners: [String: ListenerRegistration] = [:]
    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.pulsechat.network-monitor")
    private var isNetworkAvailable = true

    init(firestore: Firestore = Firestore.firestore()) {
        self.db = firestore
        startNetworkMonitor()
    }

    deinit {
        pathMonitor.cancel()
        detachAllListeners()
    }

    var currentUserPublisher: AnyPublisher<User?, Never> {
        currentUserSubject.eraseToAnyPublisher()
    }

    var connectionStatePublisher: AnyPublisher<ConnectionState, Never> {
        connectionSubject.eraseToAnyPublisher()
    }

    var conversationsPublisher: AnyPublisher<[Conversation], Never> {
        Publishers.CombineLatest(conversationsSubject, typingSubject)
            .map { conversations, typingMap in
                conversations
                    .map { convo in
                        var updated = convo
                        updated.typingUsers = typingMap[convo.id] ?? []
                        return updated
                    }
                    .sorted { lhs, rhs in
                        let lhsDate = lhs.lastMessage?.timestamp ?? .distantPast
                        let rhsDate = rhs.lastMessage?.timestamp ?? .distantPast
                        return lhsDate > rhsDate
                    }
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    var availableUsersPublisher: AnyPublisher<[User], Never> {
        availableUsersSubject
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    var errorPublisher: AnyPublisher<ChatError, Never> {
        errorSubject
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    func messagesPublisher(for conversationID: String) -> AnyPublisher<[Message], Never> {
        attachMessageListenerIfNeeded(for: conversationID)
        return messagesSubject
            .map { $0[conversationID] ?? [] }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    func typingPublisher(for conversationID: String) -> AnyPublisher<[User], Never> {
        typingSubject
            .map { $0[conversationID] ?? [] }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    // MARK: - Auth & Connection Lifecycle

    func connect(as user: User) {
        connectionSubject.send(.connecting(attempt: 1))

        if let existing = Auth.auth().currentUser {
            finalizeSignIn(firebaseUser: existing, requestedUser: user)
            return
        }

        Auth.auth().signInAnonymously { [weak self] result, error in
            guard let self else { return }
            if let error {
                self.connectionSubject.send(.disconnected)
                self.errorSubject.send(.authenticationFailed(error.localizedDescription))
                return
            }
            guard let firebaseUser = result?.user else {
                self.connectionSubject.send(.disconnected)
                self.errorSubject.send(.authenticationFailed("Missing Firebase user after sign-in."))
                return
            }
            self.finalizeSignIn(firebaseUser: firebaseUser, requestedUser: user)
        }
    }

    private func finalizeSignIn(firebaseUser: FirebaseAuth.User, requestedUser: User) {
        let changeRequest = firebaseUser.createProfileChangeRequest()
        changeRequest.displayName = requestedUser.displayName
        changeRequest.commitChanges(completion: nil)

        let signedInUser = User(
            id: firebaseUser.uid,
            displayName: requestedUser.displayName,
            avatarColorHex: requestedUser.avatarColorHex,
            isOnline: true
        )

        currentUser = signedInUser
        currentUserSubject.send(signedInUser)

        upsertUserProfile(signedInUser, isOnline: true)
        attachUsersListener(excluding: signedInUser.id)
        attachConversationsListener(for: signedInUser.id)

        connectionSubject.send(isNetworkAvailable ? .connected : .disconnected)
    }

    func disconnect() {
        if let user = currentUser {
            upsertUserProfile(user, isOnline: false)
        }
        detachAllListeners()
        try? Auth.auth().signOut()
        currentUser = nil
        currentUserSubject.send(nil)
        conversationsSubject.send([])
        availableUsersSubject.send([])
        messagesSubject.send([:])
        typingSubject.send([:])
        connectionSubject.send(.disconnected)
    }

    func reconnectNow() {
        guard let user = currentUser else { return }
        connectionSubject.send(.connecting(attempt: 1))
        db.enableNetwork { [weak self] _ in
            guard let self else { return }
            self.attachUsersListener(excluding: user.id)
            self.attachConversationsListener(for: user.id)
            if let activeID = self.activeConversationID {
                self.attachMessageListenerIfNeeded(for: activeID)
            }
            self.connectionSubject.send(self.isNetworkAvailable ? .connected : .disconnected)
        }
    }

    // MARK: - Messaging

    @discardableResult
    func sendMessage(_ text: String, in conversationID: String) -> AnyPublisher<Message, ChatError> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorSubject.send(.emptyMessage)
            return Fail(error: .emptyMessage).eraseToAnyPublisher()
        }

        guard let sender = currentUser else {
            errorSubject.send(.authenticationFailed("Please sign in first."))
            return Fail(error: .authenticationFailed("Please sign in first.")).eraseToAnyPublisher()
        }

        let messageID = UUID().uuidString
        let now = Date()
        let optimistic = Message(
            id: messageID,
            conversationID: conversationID,
            senderID: sender.id,
            senderName: sender.displayName,
            text: trimmed,
            timestamp: now,
            status: connectionSubject.value.isConnected ? .sending : .failed
        )

        if !connectionSubject.value.isConnected {
            appendLocalOptimisticMessage(optimistic, in: conversationID)
            errorSubject.send(.notConnected)
            return Fail(error: .notConnected).eraseToAnyPublisher()
        }

        let convoRef = db.collection("conversations").document(conversationID)
        let messageRef = convoRef.collection("messages").document(messageID)

        let payload: [String: Any] = [
            "senderID": sender.id,
            "senderName": sender.displayName,
            "text": trimmed,
            "timestamp": Timestamp(date: now),
            "status": MessageStatus.sent.rawValue,
            "readBy": [sender.id]
        ]

        let subject = PassthroughSubject<Message, ChatError>()

        messageRef.setData(payload) { [weak self] error in
            guard let self else { return }
            if let error {
                self.errorSubject.send(.backendError(error.localizedDescription))
                subject.send(completion: .failure(.backendError(error.localizedDescription)))
                return
            }

            var updateData: [String: Any] = [
                "lastMessageText": trimmed,
                "lastMessageSenderID": sender.id,
                "lastMessageSenderName": sender.displayName,
                "lastMessageTimestamp": Timestamp(date: now),
                "lastMessageStatus": MessageStatus.sent.rawValue,
                "typingUserIDs.\(sender.id)": FieldValue.delete()
            ]

            if let convo = self.conversationsSubject.value.first(where: { $0.id == conversationID }) {
                for participant in convo.participants where participant.id != sender.id {
                    updateData["unreadCounts.\(participant.id)"] = FieldValue.increment(Int64(1))
                }
            }

            convoRef.updateData(updateData)
            var sentMessage = optimistic
            sentMessage.status = .sent
            subject.send(sentMessage)
            subject.send(completion: .finished)
        }

        return subject.eraseToAnyPublisher()
    }

    func retryMessage(_ messageID: String, in conversationID: String) {
        guard connectionSubject.value.isConnected else {
            errorSubject.send(.notConnected)
            return
        }
        guard let existing = messagesSubject.value[conversationID]?.first(where: { $0.id == messageID }) else {
            return
        }

        var map = messagesSubject.value
        map[conversationID]?.removeAll { $0.id == messageID }
        messagesSubject.send(map)

        _ = sendMessage(existing.text, in: conversationID)
    }

    func markConversationAsRead(_ conversationID: String) {
        guard let uid = currentUser?.id else { return }
        let convoRef = db.collection("conversations").document(conversationID)
        convoRef.updateData(["unreadCounts.\(uid)": 0])

        let unreadPeerMessages = (messagesSubject.value[conversationID] ?? []).filter {
            $0.senderID != uid && $0.status != .read
        }
        guard !unreadPeerMessages.isEmpty else { return }

        let batch = db.batch()
        for msg in unreadPeerMessages {
            let ref = convoRef.collection("messages").document(msg.id)
            batch.updateData([
                "status": MessageStatus.read.rawValue,
                "readBy": FieldValue.arrayUnion([uid])
            ], forDocument: ref)
        }
        batch.commit(completion: nil)
    }

    func setActiveConversation(_ conversationID: String?) {
        activeConversationID = conversationID
        if let conversationID {
            markConversationAsRead(conversationID)
        }
    }

    func setLocalTyping(_ isTyping: Bool, in conversationID: String) {
        guard let uid = currentUser?.id, connectionSubject.value.isConnected else { return }
        let convoRef = db.collection("conversations").document(conversationID)
        if isTyping {
            convoRef.updateData(["typingUserIDs.\(uid)": Timestamp(date: Date())])
        } else {
            convoRef.updateData(["typingUserIDs.\(uid)": FieldValue.delete()])
        }
    }

    func createConversation(title: String, participants: [User], isGroup: Bool) -> Conversation {
        let currentUID = currentUser?.id ?? ""
        let currentName = currentUser?.displayName ?? "You"
        let currentColor = currentUser?.avatarColorHex ?? User.paletteHexes[0]

        // Reuse existing 1-on-1 DM when creating a direct chat with a single peer
        if !isGroup, participants.count == 1, let peer = participants.first,
           let existing = conversationsSubject.value.first(where: {
               !$0.isGroup && $0.participants.count == 1 && $0.participants.first?.id == peer.id
           }) {
            return existing
        }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let convoTitle: String
        if !cleanTitle.isEmpty {
            convoTitle = cleanTitle
        } else if let firstPeer = participants.first {
            convoTitle = participants.count == 1
                ? firstPeer.displayName
                : participants.map(\.displayName).joined(separator: ", ")
        } else {
            convoTitle = "New Room"
        }

        let palette = participants.first?.avatarColorHex ?? (User.paletteHexes.randomElement() ?? "#4F46E5")
        let convoID = UUID().uuidString
        let now = Date()

        var allParticipantIDs = [currentUID]
        var participantNames: [String: String] = [currentUID: currentName]
        var participantColors: [String: String] = [currentUID: currentColor]
        var unreadCounts: [String: Int] = [currentUID: 0]

        for peer in participants where peer.id != currentUID {
            allParticipantIDs.append(peer.id)
            participantNames[peer.id] = peer.displayName
            participantColors[peer.id] = peer.avatarColorHex
            unreadCounts[peer.id] = 0
        }

        let conversation = Conversation(
            id: convoID,
            title: convoTitle,
            participants: participants,
            avatarColorHex: palette,
            unreadCount: 0,
            lastMessage: nil,
            isGroup: isGroup
        )

        let data: [String: Any] = [
            "title": convoTitle,
            "isGroup": isGroup,
            "avatarColorHex": palette,
            "participantIDs": allParticipantIDs,
            "participantNames": participantNames,
            "participantColors": participantColors,
            "unreadCounts": unreadCounts,
            "createdAt": Timestamp(date: now),
            "lastMessageTimestamp": Timestamp(date: now)
        ]

        db.collection("conversations").document(convoID).setData(data) { [weak self] error in
            if let error {
                self?.errorSubject.send(.backendError(error.localizedDescription))
            }
        }

        return conversation
    }

    // MARK: - Firestore Snapshot Listeners

    private func attachUsersListener(excluding currentUID: String) {
        usersListener?.remove()

        usersListener = db.collection("users")
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self else { return }
                if let error {
                    self.errorSubject.send(.backendError(error.localizedDescription))
                    return
                }
                guard let documents = snapshot?.documents else { return }

                let users: [User] = documents.compactMap { doc in
                    guard doc.documentID != currentUID else { return nil }
                    let data = doc.data()
                    let name = data["displayName"] as? String ?? "User"
                    let colorHex = data["avatarColorHex"] as? String ?? User.paletteHexes[0]
                    let isOnline = data["isOnline"] as? Bool ?? false
                    return User(
                        id: doc.documentID,
                        displayName: name,
                        avatarColorHex: colorHex,
                        isOnline: isOnline
                    )
                }
                .sorted { lhs, rhs in
                    if lhs.isOnline != rhs.isOnline {
                        return lhs.isOnline && !rhs.isOnline
                    }
                    return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
                }

                self.availableUsersSubject.send(users)
            }
    }

    private func attachConversationsListener(for uid: String) {
        conversationsListener?.remove()

        conversationsListener = db.collection("conversations")
            .whereField("participantIDs", arrayContains: uid)
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self else { return }
                if let error {
                    self.errorSubject.send(.backendError(error.localizedDescription))
                    return
                }
                guard let documents = snapshot?.documents else { return }

                let onlineByID = Dictionary(
                    uniqueKeysWithValues: self.availableUsersSubject.value.map { ($0.id, $0.isOnline) }
                )

                var parsedConversations: [Conversation] = []
                var typingMap: [String: [User]] = [:]

                for doc in documents {
                    let data = doc.data()
                    let convoID = doc.documentID
                    let title = data["title"] as? String ?? "Chat"
                    let isGroup = data["isGroup"] as? Bool ?? false
                    let avatarColorHex = data["avatarColorHex"] as? String ?? "#0EA5E9"
                    let participantIDs = data["participantIDs"] as? [String] ?? []
                    let participantNames = data["participantNames"] as? [String: String] ?? [:]
                    let participantColors = data["participantColors"] as? [String: String] ?? [:]
                    let unreadCounts = data["unreadCounts"] as? [String: Int] ?? [:]

                    let peers: [User] = participantIDs
                        .filter { $0 != uid }
                        .map { peerID in
                            User(
                                id: peerID,
                                displayName: participantNames[peerID] ?? "Member",
                                avatarColorHex: participantColors[peerID] ?? "#4F46E5",
                                isOnline: onlineByID[peerID] ?? false
                            )
                        }

                    // For 1-on-1 DMs, show the peer's display name dynamically
                    let resolvedTitle = (!isGroup && peers.count == 1)
                        ? peers[0].displayName
                        : title

                    var lastMessage: Message?
                    if let text = data["lastMessageText"] as? String,
                       let senderID = data["lastMessageSenderID"] as? String,
                       let senderName = data["lastMessageSenderName"] as? String {
                        let ts = (data["lastMessageTimestamp"] as? Timestamp)?.dateValue() ?? Date()
                        let rawStatus = data["lastMessageStatus"] as? String ?? MessageStatus.sent.rawValue
                        lastMessage = Message(
                            id: "\(convoID)-preview",
                            conversationID: convoID,
                            senderID: senderID,
                            senderName: senderName,
                            text: text,
                            timestamp: ts,
                            status: MessageStatus(rawValue: rawStatus) ?? .sent
                        )
                    }

                    if let typingDict = data["typingUserIDs"] as? [String: Timestamp] {
                        let now = Date()
                        let activeTypers = typingDict.compactMap { typerID, ts -> User? in
                            guard typerID != uid, now.timeIntervalSince(ts.dateValue()) < 6.0 else {
                                return nil
                            }
                            return User(
                                id: typerID,
                                displayName: participantNames[typerID] ?? "Someone",
                                avatarColorHex: participantColors[typerID] ?? "#0EA5E9",
                                isOnline: true
                            )
                        }
                        typingMap[convoID] = activeTypers
                    }

                    let convo = Conversation(
                        id: convoID,
                        title: resolvedTitle,
                        participants: peers,
                        avatarColorHex: avatarColorHex,
                        unreadCount: unreadCounts[uid] ?? 0,
                        lastMessage: lastMessage,
                        typingUsers: typingMap[convoID] ?? [],
                        isGroup: isGroup
                    )
                    parsedConversations.append(convo)
                }

                self.typingSubject.send(typingMap)
                self.conversationsSubject.send(parsedConversations)
            }
    }

    private func attachMessageListenerIfNeeded(for conversationID: String) {
        guard messageListeners[conversationID] == nil else { return }

        let listener = db.collection("conversations")
            .document(conversationID)
            .collection("messages")
            .order(by: "timestamp", descending: false)
            .addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
                guard let self else { return }
                if let error {
                    self.errorSubject.send(.backendError(error.localizedDescription))
                    return
                }
                guard let documents = snapshot?.documents else { return }

                let currentUID = self.currentUser?.id
                let messages: [Message] = documents.compactMap { doc in
                    let data = doc.data()
                    guard let senderID = data["senderID"] as? String,
                          let text = data["text"] as? String else {
                        return nil
                    }
                    let senderName = data["senderName"] as? String ?? "Member"
                    let timestamp = (data["timestamp"] as? Timestamp)?.dateValue() ?? Date()
                    let readBy = data["readBy"] as? [String] ?? []
                    let rawStatus = data["status"] as? String ?? MessageStatus.sent.rawValue

                    let status: MessageStatus
                    if doc.metadata.hasPendingWrites {
                        status = .sending
                    } else if readBy.contains(where: { $0 != senderID }) {
                        status = .read
                    } else {
                        status = MessageStatus(rawValue: rawStatus) ?? .sent
                    }

                    return Message(
                        id: doc.documentID,
                        conversationID: conversationID,
                        senderID: senderID,
                        senderName: senderName,
                        text: text,
                        timestamp: timestamp,
                        status: status
                    )
                }

                var allMessages = self.messagesSubject.value
                allMessages[conversationID] = messages
                self.messagesSubject.send(allMessages)

                if self.activeConversationID == conversationID,
                   let uid = currentUID,
                   messages.contains(where: { $0.senderID != uid && $0.status != .read }) {
                    self.markConversationAsRead(conversationID)
                }
            }

        messageListeners[conversationID] = listener
    }

    // MARK: - Helpers

    private func upsertUserProfile(_ user: User, isOnline: Bool) {
        db.collection("users").document(user.id).setData([
            "displayName": user.displayName,
            "avatarColorHex": user.avatarColorHex,
            "isOnline": isOnline,
            "lastSeenAt": Timestamp(date: Date())
        ], merge: true)
    }

    private func appendLocalOptimisticMessage(_ message: Message, in conversationID: String) {
        var map = messagesSubject.value
        var thread = map[conversationID] ?? []
        thread.append(message)
        map[conversationID] = thread
        messagesSubject.send(map)
    }

    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isNetworkAvailable = (path.status == .satisfied)
                guard self.currentUser != nil else { return }
                self.connectionSubject.send(self.isNetworkAvailable ? .connected : .disconnected)
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    private func detachAllListeners() {
        conversationsListener?.remove()
        conversationsListener = nil
        usersListener?.remove()
        usersListener = nil
        messageListeners.values.forEach { $0.remove() }
        messageListeners.removeAll()
    }
}
