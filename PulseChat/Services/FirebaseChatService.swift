import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import Network

/// Live Firebase real-time chat transport powered by Cloud Firestore,
/// Firebase Anonymous Auth, NWPathMonitor, and Combine publishers.
final class FirebaseChatService: ChatServiceProtocol {
    private static let chunkSizeBytes = 512 * 1024 // 512 KB per Firestore document chunk

    private(set) var currentUser: User?

    private let db: Firestore
    private let currentUserSubject = CurrentValueSubject<User?, Never>(nil)
    private let connectionSubject = CurrentValueSubject<ConnectionState, Never>(.disconnected)
    private let conversationsSubject = CurrentValueSubject<[Conversation], Never>([])
    private let availableUsersSubject = CurrentValueSubject<[User], Never>([])
    private let messagesSubject = CurrentValueSubject<[String: [Message]], Never>([:])
    private let typingSubject = CurrentValueSubject<[String: [User]], Never>([:])
    private let uploadProgressSubject = CurrentValueSubject<[String: Double], Never>([:])
    private let activeCallSubject = CurrentValueSubject<CallSession?, Never>(nil)
    private let errorSubject = PassthroughSubject<ChatError, Never>()

    private var activeConversationID: String?
    private var conversationsListener: ListenerRegistration?
    private var usersListener: ListenerRegistration?
    private var callsListener: ListenerRegistration?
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

    var activeCallPublisher: AnyPublisher<CallSession?, Never> {
        activeCallSubject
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

    func uploadProgressPublisher(for conversationID: String) -> AnyPublisher<Double?, Never> {
        uploadProgressSubject
            .map { $0[conversationID] }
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
        attachCallsListener(for: signedInUser.id)

        connectionSubject.send(isNetworkAvailable ? .connected : .disconnected)
    }

    func disconnect() {
        if let activeCall = activeCallSubject.value {
            endCall(activeCall.id)
        }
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
        activeCallSubject.send(nil)
        connectionSubject.send(.disconnected)
    }

    func reconnectNow() {
        guard let user = currentUser else { return }
        connectionSubject.send(.connecting(attempt: 1))
        db.enableNetwork { [weak self] _ in
            guard let self else { return }
            self.attachUsersListener(excluding: user.id)
            self.attachConversationsListener(for: user.id)
            self.attachCallsListener(for: user.id)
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

            self.updateConversationPreview(
                conversationID: conversationID,
                previewText: trimmed,
                sender: sender,
                timestamp: now
            )
            var sentMessage = optimistic
            sentMessage.status = .sent
            subject.send(sentMessage)
            subject.send(completion: .finished)
        }

        return subject.eraseToAnyPublisher()
    }

    @discardableResult
    func sendAttachment(
        from url: URL,
        caption: String,
        kindOverride: AttachmentKind? = nil,
        durationSeconds: TimeInterval? = nil,
        in conversationID: String
    ) -> AnyPublisher<Message, ChatError> {
        guard let sender = currentUser else {
            let err = ChatError.authenticationFailed("Please sign in first.")
            errorSubject.send(err)
            return Fail(error: err).eraseToAnyPublisher()
        }

        guard connectionSubject.value.isConnected else {
            errorSubject.send(.notConnected)
            return Fail(error: .notConnected).eraseToAnyPublisher()
        }

        let subject = PassthroughSubject<Message, ChatError>()
        let cleanCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            do {
                let prepared = try AttachmentPackager.prepare(
                    from: url,
                    kindOverride: kindOverride,
                    durationSeconds: durationSeconds
                )
                let fileData = try Data(contentsOf: prepared.localFileURL)
                try? FileManager.default.removeItem(at: prepared.localFileURL.deletingLastPathComponent())

                let chunks = Self.splitIntoChunks(fileData, chunkSize: Self.chunkSizeBytes)
                let messageID = UUID().uuidString
                let now = Date()
                let storagePath = "conversations/\(conversationID)/attachments/\(messageID)"

                // Cache locally right away so image/video bubble previews appear immediately for the sender.
                let localCacheURL = Self.cachedFileURL(storagePath: storagePath, fileName: prepared.name)
                try? FileManager.default.createDirectory(
                    at: localCacheURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try? fileData.write(to: localCacheURL, options: .atomic)

                self.setUploadProgress(0.05, for: conversationID)

                self.uploadChunks(chunks, index: 0, to: storagePath, conversationID: conversationID) { [weak self] error in
                    guard let self else { return }
                    if let error {
                        self.setUploadProgress(nil, for: conversationID)
                        let err = ChatError.uploadFailed(error.localizedDescription)
                        self.errorSubject.send(err)
                        subject.send(completion: .failure(err))
                        return
                    }

                    let attachment = MessageAttachment(
                        name: prepared.name,
                        kind: prepared.kind,
                        sizeBytes: prepared.sizeBytes,
                        itemCount: prepared.itemCount,
                        chunkCount: chunks.count,
                        mimeType: prepared.mimeType,
                        storagePath: storagePath,
                        durationSeconds: prepared.durationSeconds
                    )

                    let fallbackLabel = "\(attachment.defaultCaptionPrefix) \(prepared.name)"
                    let displayText = cleanCaption.isEmpty ? fallbackLabel : cleanCaption

                    var attachmentPayload: [String: Any] = [
                        "name": attachment.name,
                        "kind": attachment.kind.rawValue,
                        "sizeBytes": attachment.sizeBytes,
                        "chunkCount": attachment.chunkCount,
                        "mimeType": attachment.mimeType,
                        "storagePath": attachment.storagePath
                    ]
                    if let itemCount = attachment.itemCount {
                        attachmentPayload["itemCount"] = itemCount
                    }
                    if let durationSeconds = attachment.durationSeconds {
                        attachmentPayload["durationSeconds"] = durationSeconds
                    }

                    let payload: [String: Any] = [
                        "senderID": sender.id,
                        "senderName": sender.displayName,
                        "text": displayText,
                        "timestamp": Timestamp(date: now),
                        "status": MessageStatus.sent.rawValue,
                        "readBy": [sender.id],
                        "attachment": attachmentPayload
                    ]

                    let messageRef = self.db.collection("conversations")
                        .document(conversationID)
                        .collection("messages")
                        .document(messageID)

                    messageRef.setData(payload) { [weak self] error in
                        guard let self else { return }
                        self.setUploadProgress(nil, for: conversationID)
                        if let error {
                            let err = ChatError.backendError(error.localizedDescription)
                            self.errorSubject.send(err)
                            subject.send(completion: .failure(err))
                            return
                        }

                        self.updateConversationPreview(
                            conversationID: conversationID,
                            previewText: displayText,
                            sender: sender,
                            timestamp: now
                        )

                        let sentMessage = Message(
                            id: messageID,
                            conversationID: conversationID,
                            senderID: sender.id,
                            senderName: sender.displayName,
                            text: displayText,
                            timestamp: now,
                            status: .sent,
                            attachment: attachment
                        )
                        subject.send(sentMessage)
                        subject.send(completion: .finished)
                    }
                }
            } catch let chatError as ChatError {
                DispatchQueue.main.async {
                    self.setUploadProgress(nil, for: conversationID)
                    self.errorSubject.send(chatError)
                    subject.send(completion: .failure(chatError))
                }
            } catch {
                DispatchQueue.main.async {
                    self.setUploadProgress(nil, for: conversationID)
                    let err = ChatError.fileReadFailed(error.localizedDescription)
                    self.errorSubject.send(err)
                    subject.send(completion: .failure(err))
                }
            }
        }

        return subject.eraseToAnyPublisher()
    }

    func downloadAttachment(_ attachment: MessageAttachment) -> AnyPublisher<URL, ChatError> {
        let subject = PassthroughSubject<URL, ChatError>()
        let destinationURL = Self.cachedFileURL(storagePath: attachment.storagePath, fileName: attachment.name)
        let cacheDir = destinationURL.deletingLastPathComponent()

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            return Just(destinationURL)
                .setFailureType(to: ChatError.self)
                .receive(on: DispatchQueue.main)
                .eraseToAnyPublisher()
        }

        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        db.document(attachment.storagePath)
            .collection("chunks")
            .order(by: "index", descending: false)
            .getDocuments { [weak self] snapshot, error in
                if let error {
                    DispatchQueue.main.async {
                        let err = ChatError.backendError("Download failed: \(error.localizedDescription)")
                        self?.errorSubject.send(err)
                        subject.send(completion: .failure(err))
                    }
                    return
                }

                guard let documents = snapshot?.documents, !documents.isEmpty else {
                    DispatchQueue.main.async {
                        let err = ChatError.backendError("Attachment data could not be found in Firestore.")
                        self?.errorSubject.send(err)
                        subject.send(completion: .failure(err))
                    }
                    return
                }

                var assembled = Data()
                for doc in documents {
                    if let chunk = doc.data()["data"] as? Data {
                        assembled.append(chunk)
                    }
                }

                do {
                    try assembled.write(to: destinationURL, options: .atomic)
                    DispatchQueue.main.async {
                        subject.send(destinationURL)
                        subject.send(completion: .finished)
                    }
                } catch {
                    DispatchQueue.main.async {
                        let err = ChatError.fileReadFailed(error.localizedDescription)
                        self?.errorSubject.send(err)
                        subject.send(completion: .failure(err))
                    }
                }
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

                    var attachment: MessageAttachment?
                    if let attDict = data["attachment"] as? [String: Any],
                       let attName = attDict["name"] as? String,
                       let rawKind = attDict["kind"] as? String,
                       let kind = AttachmentKind(rawValue: rawKind),
                       let storagePath = attDict["storagePath"] as? String {
                        let sizeBytes = (attDict["sizeBytes"] as? NSNumber)?.int64Value ?? 0
                        let itemCount = (attDict["itemCount"] as? NSNumber)?.intValue
                        let chunkCount = (attDict["chunkCount"] as? NSNumber)?.intValue ?? 1
                        let mimeType = attDict["mimeType"] as? String ?? "application/octet-stream"
                        let durationSeconds = (attDict["durationSeconds"] as? NSNumber)?.doubleValue
                        attachment = MessageAttachment(
                            name: attName,
                            kind: kind,
                            sizeBytes: sizeBytes,
                            itemCount: itemCount,
                            chunkCount: chunkCount,
                            mimeType: mimeType,
                            storagePath: storagePath,
                            durationSeconds: durationSeconds
                        )
                    }

                    return Message(
                        id: doc.documentID,
                        conversationID: conversationID,
                        senderID: senderID,
                        senderName: senderName,
                        text: text,
                        timestamp: timestamp,
                        status: status,
                        attachment: attachment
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

    // MARK: - Calls

    func startCall(in conversation: Conversation, type: CallType) {
        guard let caller = currentUser else {
            errorSubject.send(.authenticationFailed("Please sign in first."))
            return
        }
        guard connectionSubject.value.isConnected else {
            errorSubject.send(.notConnected)
            return
        }

        let callID = UUID().uuidString
        let now = Date()
        var participantIDs = [caller.id]
        for peer in conversation.participants where peer.id != caller.id {
            participantIDs.append(peer.id)
        }

        let session = CallSession(
            id: callID,
            conversationID: conversation.id,
            conversationTitle: conversation.title,
            callerID: caller.id,
            callerName: caller.displayName,
            participantIDs: participantIDs,
            type: type,
            status: .ringing,
            startedAt: now
        )
        activeCallSubject.send(session)

        let payload: [String: Any] = [
            "conversationID": conversation.id,
            "conversationTitle": conversation.title,
            "callerID": caller.id,
            "callerName": caller.displayName,
            "participantIDs": participantIDs,
            "type": type.rawValue,
            "status": CallStatus.ringing.rawValue,
            "startedAt": Timestamp(date: now)
        ]

        db.collection("calls").document(callID).setData(payload) { [weak self] error in
            if let error {
                self?.errorSubject.send(.backendError("Could not start call: \(error.localizedDescription)"))
                self?.activeCallSubject.send(nil)
            }
        }

        let callLogText = type == .video ? "📹 Started a Video Call" : "📞 Started a Voice Call"
        _ = sendMessage(callLogText, in: conversation.id)
    }

    func answerCall(_ callID: String) {
        let now = Date()
        if var current = activeCallSubject.value, current.id == callID {
            current.status = .active
            current.answeredAt = now
            activeCallSubject.send(current)
        }

        db.collection("calls").document(callID).updateData([
            "status": CallStatus.active.rawValue,
            "answeredAt": Timestamp(date: now)
        ])
    }

    func declineCall(_ callID: String) {
        if activeCallSubject.value?.id == callID {
            activeCallSubject.send(nil)
        }
        db.collection("calls").document(callID).updateData([
            "status": CallStatus.declined.rawValue,
            "endedAt": Timestamp(date: Date())
        ])
    }

    func endCall(_ callID: String) {
        if activeCallSubject.value?.id == callID {
            activeCallSubject.send(nil)
        }
        db.collection("calls").document(callID).updateData([
            "status": CallStatus.ended.rawValue,
            "endedAt": Timestamp(date: Date())
        ])
    }

    private func attachCallsListener(for uid: String) {
        callsListener?.remove()

        callsListener = db.collection("calls")
            .whereField("participantIDs", arrayContains: uid)
            .whereField("status", in: [CallStatus.ringing.rawValue, CallStatus.active.rawValue])
            .addSnapshotListener { [weak self] snapshot, error in
                guard let self else { return }
                if let error {
                    self.errorSubject.send(.backendError(error.localizedDescription))
                    return
                }
                guard let documents = snapshot?.documents else { return }

                let now = Date()
                let parsed: [CallSession] = documents.compactMap { doc in
                    let data = doc.data()
                    guard let conversationID = data["conversationID"] as? String,
                          let callerID = data["callerID"] as? String,
                          let rawType = data["type"] as? String,
                          let type = CallType(rawValue: rawType),
                          let rawStatus = data["status"] as? String,
                          let status = CallStatus(rawValue: rawStatus) else {
                        return nil
                    }
                    let startedAt = (data["startedAt"] as? Timestamp)?.dateValue() ?? now
                    // Ignore stale ringing calls older than 90 seconds
                    if status == .ringing && now.timeIntervalSince(startedAt) > 90 {
                        return nil
                    }
                    let answeredAt = (data["answeredAt"] as? Timestamp)?.dateValue()
                    return CallSession(
                        id: doc.documentID,
                        conversationID: conversationID,
                        conversationTitle: data["conversationTitle"] as? String ?? "Call",
                        callerID: callerID,
                        callerName: data["callerName"] as? String ?? "Caller",
                        participantIDs: data["participantIDs"] as? [String] ?? [],
                        type: type,
                        status: status,
                        startedAt: startedAt,
                        answeredAt: answeredAt
                    )
                }
                .sorted { $0.startedAt > $1.startedAt }

                self.activeCallSubject.send(parsed.first)
            }
    }

    // MARK: - Helpers

    private static func cachedFileURL(storagePath: String, fileName: String) -> URL {
        let safeFolder = storagePath
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        return FileManager.default.temporaryDirectory
            .appendingPathComponent("PulseChatDownloads", isDirectory: true)
            .appendingPathComponent(safeFolder, isDirectory: true)
            .appendingPathComponent(fileName)
    }

    private static func splitIntoChunks(_ data: Data, chunkSize: Int) -> [Data] {
        guard !data.isEmpty else { return [Data()] }
        var chunks: [Data] = []
        chunks.reserveCapacity((data.count + chunkSize - 1) / chunkSize)
        var offset = 0
        while offset < data.count {
            let end = min(offset + chunkSize, data.count)
            chunks.append(data.subdata(in: offset..<end))
            offset = end
        }
        return chunks
    }

    private func uploadChunks(
        _ chunks: [Data],
        index: Int,
        to attachmentPath: String,
        conversationID: String,
        completion: @escaping (Error?) -> Void
    ) {
        guard index < chunks.count else {
            completion(nil)
            return
        }

        let chunkID = String(format: "%04d", index)
        let chunkRef = db.document(attachmentPath).collection("chunks").document(chunkID)
        chunkRef.setData([
            "index": index,
            "data": chunks[index]
        ]) { [weak self] error in
            if let error {
                completion(error)
                return
            }
            let progress = max(0.05, (Double(index + 1) / Double(chunks.count)) * 0.95)
            self?.setUploadProgress(progress, for: conversationID)
            self?.uploadChunks(
                chunks,
                index: index + 1,
                to: attachmentPath,
                conversationID: conversationID,
                completion: completion
            )
        }
    }

    private func updateConversationPreview(
        conversationID: String,
        previewText: String,
        sender: User,
        timestamp: Date
    ) {
        var updateData: [String: Any] = [
            "lastMessageText": previewText,
            "lastMessageSenderID": sender.id,
            "lastMessageSenderName": sender.displayName,
            "lastMessageTimestamp": Timestamp(date: timestamp),
            "lastMessageStatus": MessageStatus.sent.rawValue,
            "typingUserIDs.\(sender.id)": FieldValue.delete()
        ]

        if let convo = conversationsSubject.value.first(where: { $0.id == conversationID }) {
            for participant in convo.participants where participant.id != sender.id {
                updateData["unreadCounts.\(participant.id)"] = FieldValue.increment(Int64(1))
            }
        }

        db.collection("conversations").document(conversationID).updateData(updateData)
    }

    private func setUploadProgress(_ progress: Double?, for conversationID: String) {
        DispatchQueue.main.async {
            var map = self.uploadProgressSubject.value
            map[conversationID] = progress
            self.uploadProgressSubject.send(map)
        }
    }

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
        callsListener?.remove()
        callsListener = nil
        messageListeners.values.forEach { $0.remove() }
        messageListeners.removeAll()
    }
}
