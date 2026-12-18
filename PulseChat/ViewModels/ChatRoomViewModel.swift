import Combine
import Foundation

/// Drives an active chat room: message stream, typing indicators, media/file uploads, calls, and send/retry actions.
final class ChatRoomViewModel: ObservableObject {
    @Published var draftText: String = ""
    @Published private(set) var messages: [Message] = []
    @Published private(set) var typingUsers: [User] = []
    @Published private(set) var connectionState: ConnectionState = .disconnected
    @Published private(set) var canSend: Bool = false
    @Published private(set) var uploadProgress: Double?
    @Published private(set) var downloadingMessageID: String?
    @Published private(set) var cachedMediaURLs: [String: URL] = [:]
    @Published var previewFileURL: URL?
    @Published var errorBannerMessage: String?

    let conversation: Conversation
    let currentUserID: String

    private let chatService: ChatServiceProtocol
    private var requestedMediaPaths = Set<String>()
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

        chatService.uploadProgressPublisher(for: conversation.id)
            .receive(on: DispatchQueue.main)
            .assign(to: &$uploadProgress)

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

    var isUploading: Bool {
        uploadProgress != nil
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

    func sendAttachment(
        from url: URL,
        captionOverride: String? = nil,
        kindOverride: AttachmentKind? = nil,
        durationSeconds: TimeInterval? = nil
    ) {
        let caption = (captionOverride ?? draftText).trimmingCharacters(in: .whitespacesAndNewlines)
        draftText = ""
        errorBannerMessage = nil

        chatService.sendAttachment(
            from: url,
            caption: caption,
            kindOverride: kindOverride,
            durationSeconds: durationSeconds,
            in: conversation.id
        )
        .sink(
            receiveCompletion: { _ in },
            receiveValue: { [weak self] message in
                if let attachment = message.attachment,
                   attachment.kind == .image || attachment.kind == .video {
                    self?.loadMediaPreviewIfNeeded(for: attachment)
                }
            }
        )
        .store(in: &cancellables)
    }

    func loadMediaPreviewIfNeeded(for attachment: MessageAttachment) {
        guard attachment.kind == .image || attachment.kind == .video else { return }
        guard cachedMediaURLs[attachment.storagePath] == nil,
              !requestedMediaPaths.contains(attachment.storagePath) else {
            return
        }
        requestedMediaPaths.insert(attachment.storagePath)

        chatService.downloadAttachment(attachment)
            .sink(
                receiveCompletion: { [weak self] completion in
                    if case .failure = completion {
                        self?.requestedMediaPaths.remove(attachment.storagePath)
                    }
                },
                receiveValue: { [weak self] localURL in
                    self?.cachedMediaURLs[attachment.storagePath] = localURL
                }
            )
            .store(in: &cancellables)
    }

    func openAttachment(_ attachment: MessageAttachment, messageID: String) {
        errorBannerMessage = nil
        downloadingMessageID = messageID

        chatService.downloadAttachment(attachment)
            .sink(
                receiveCompletion: { [weak self] _ in
                    self?.downloadingMessageID = nil
                },
                receiveValue: { [weak self] localURL in
                    self?.previewFileURL = localURL
                }
            )
            .store(in: &cancellables)
    }

    func startAudioCall() {
        errorBannerMessage = nil
        chatService.startCall(in: conversation, type: .audio)
    }

    func startVideoCall() {
        errorBannerMessage = nil
        chatService.startCall(in: conversation, type: .video)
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
