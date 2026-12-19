import AVFoundation
import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// Live chat room showing streaming messages, typing indicators, media/file/voice uploads, calls, and receipts.
struct ChatRoomView: View {
    @StateObject private var viewModel: ChatRoomViewModel
    @FocusState private var isComposerFocused: Bool

    @State private var isShowingFileImporter = false
    @State private var isShowingFolderImporter = false
    @State private var isShowingCameraPicker = false
    @State private var isShowingPhotosPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isShowingVoiceRecorder = false
    @State private var isShowingCameraUnavailableAlert = false
    @State private var pendingMediaAttachment: PendingMediaAttachment?

    init(conversation: Conversation, currentUserID: String, chatService: ChatServiceProtocol) {
        _viewModel = StateObject(
            wrappedValue: ChatRoomViewModel(
                conversation: conversation,
                currentUserID: currentUserID,
                chatService: chatService
            )
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            ConnectionBannerView(state: viewModel.connectionState) {
                viewModel.reconnectNow()
            }
            .animation(.easeInOut(duration: 0.25), value: viewModel.connectionState)

            if let errorText = viewModel.errorBannerMessage {
                errorBanner(errorText)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(viewModel.messages) { message in
                            messageRow(for: message)
                                .id(message.id)
                        }

                        if let typingText = viewModel.typingBannerText {
                            TypingIndicatorBubble(label: typingText)
                                .id("typing-indicator")
                                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
                .onChange(of: viewModel.messages.count) { _, _ in
                    scrollToBottom(proxy: proxy)
                }
                .onChange(of: viewModel.typingUsers.count) { _, _ in
                    scrollToBottom(proxy: proxy)
                }
                .onAppear {
                    scrollToBottom(proxy: proxy, animated: false)
                }
            }

            if let progress = viewModel.uploadProgress {
                uploadProgressBar(progress)
            }

            Divider()
            composerBar
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                headerTitleView
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    viewModel.startAudioCall()
                } label: {
                    Image(systemName: "phone.fill")
                }
                .disabled(!viewModel.connectionState.isConnected)
                .accessibilityLabel("Voice Call")

                Button {
                    viewModel.startVideoCall()
                } label: {
                    Image(systemName: "video.fill")
                }
                .disabled(!viewModel.connectionState.isConnected)
                .accessibilityLabel("Video Call")

                Image(systemName: viewModel.connectionState.isConnected ? "wifi" : "wifi.slash")
                    .foregroundStyle(viewModel.connectionState.indicatorColor)
                    .accessibilityLabel(viewModel.connectionState.statusText)
            }
        }
        .onAppear {
            viewModel.onAppear()
        }
        .onDisappear {
            viewModel.onDisappear()
        }
        .background(
            Group {
                Color.clear
                    .fileImporter(
                        isPresented: $isShowingFileImporter,
                        allowedContentTypes: [.item],
                        allowsMultipleSelection: false
                    ) { result in
                        handleImporterResult(result, kindOverride: nil)
                    }

                Color.clear
                    .fileImporter(
                        isPresented: $isShowingFolderImporter,
                        allowedContentTypes: [.folder],
                        allowsMultipleSelection: false
                    ) { result in
                        handleImporterResult(result, kindOverride: .folder)
                    }
            }
        )
        .fullScreenCover(isPresented: $isShowingCameraPicker) {
            CameraCapturePicker(
                onPicked: { url, kind in
                    presentMediaPreview(url: url, kind: kind)
                },
                onError: { message in
                    viewModel.errorBannerMessage = message
                }
            )
            .ignoresSafeArea()
        }
        .photosPicker(
            isPresented: $isShowingPhotosPicker,
            selection: $selectedPhotoItem,
            matching: PhotosPickerLoader.filter,
            preferredItemEncoding: .current
        )
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            selectedPhotoItem = nil
            Task {
                do {
                    let (url, kind) = try await PhotosPickerLoader.load(item)
                    presentMediaPreview(url: url, kind: kind)
                } catch {
                    viewModel.errorBannerMessage = error.localizedDescription
                }
            }
        }
        .sheet(item: $pendingMediaAttachment) { item in
            MediaSendPreviewSheet(
                item: item,
                caption: viewModel.draftText,
                onCancel: {
                    try? FileManager.default.removeItem(at: item.url)
                },
                onSend: { finalCaption in
                    viewModel.sendAttachment(
                        from: item.url,
                        captionOverride: finalCaption,
                        kindOverride: item.kind
                    )
                }
            )
        }
        .sheet(isPresented: $isShowingVoiceRecorder) {
            VoiceRecorderSheet { audioURL, duration in
                viewModel.sendAttachment(from: audioURL, kindOverride: .audio, durationSeconds: duration)
            }
        }
        .quickLookPreview($viewModel.previewFileURL)
        .alert("Camera Unavailable", isPresented: $isShowingCameraUnavailableAlert) {
            Button("Choose Photos & Videos") {
                isShowingPhotosPicker = true
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text("The camera is not available on this device/Simulator. Use Photos & Videos or run on a physical iPhone.")
        }
    }

    private func messageRow(for message: Message) -> MessageBubbleView {
        let isOutgoing: Bool = viewModel.isOutgoing(message)
        let showSenderName: Bool = viewModel.conversation.isGroup && !isOutgoing
        let isDownloading: Bool = viewModel.downloadingMessageID == message.id
        var localMediaURL: URL? = nil
        if let attachment = message.attachment {
            localMediaURL = viewModel.cachedMediaURLs[attachment.storagePath]
        }

        let onAppearAttachment: (MessageAttachment) -> Void = { attachment in
            viewModel.loadMediaPreviewIfNeeded(for: attachment)
        }
        let onOpenAttachment: (MessageAttachment) -> Void = { attachment in
            viewModel.openAttachment(attachment, messageID: message.id)
        }
        let onRetry: () -> Void = {
            viewModel.retry(message)
        }

        return MessageBubbleView(
            message: message,
            isOutgoing: isOutgoing,
            showSenderName: showSenderName,
            isDownloading: isDownloading,
            localMediaURL: localMediaURL,
            onAppearAttachment: onAppearAttachment,
            onOpenAttachment: onOpenAttachment,
            onRetry: onRetry
        )
    }

    private var headerTitleView: some View {
        HStack(spacing: 8) {
            AvatarView(
                initials: viewModel.conversation.initials,
                color: viewModel.conversation.avatarColor,
                size: 30,
                showOnlineBadge: true,
                isOnline: viewModel.conversation.hasOnlineParticipant
            )

            VStack(alignment: .leading, spacing: 1) {
                Text(viewModel.conversation.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)

                Text(subtitleText)
                    .font(.caption2)
                    .foregroundStyle(viewModel.typingBannerText != nil ? Color.accentColor : Color.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var subtitleText: String {
        if let typing = viewModel.typingBannerText {
            return typing
        }
        if !viewModel.connectionState.isConnected {
            return viewModel.connectionState.statusText
        }
        if viewModel.conversation.isGroup {
            return "\(viewModel.conversation.participants.count + 1) members"
        }
        return viewModel.conversation.hasOnlineParticipant ? "Online" : "Away"
    }

    private var composerBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            Menu {
                Button {
                    if CameraCapturePicker.isCameraAvailable {
                        isShowingCameraPicker = true
                    } else {
                        isShowingCameraUnavailableAlert = true
                    }
                } label: {
                    Label("Camera", systemImage: "camera.fill")
                }

                Button {
                    isShowingPhotosPicker = true
                } label: {
                    Label("Photos & Videos", systemImage: "photo.on.rectangle.angled")
                }

                Button {
                    isShowingVoiceRecorder = true
                } label: {
                    Label("Voice Recorder", systemImage: "mic.fill")
                }

                Divider()

                Button {
                    isShowingFileImporter = true
                } label: {
                    Label("Upload File", systemImage: "doc.badge.plus")
                }

                Button {
                    isShowingFolderImporter = true
                } label: {
                    Label("Upload Folder", systemImage: "folder.badge.plus")
                }
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(
                        viewModel.isUploading || !viewModel.connectionState.isConnected
                            ? Color.gray.opacity(0.4)
                            : Color.accentColor
                    )
            }
            .disabled(viewModel.isUploading || !viewModel.connectionState.isConnected)
            .accessibilityLabel("Attach Media, Voice Note, File, or Folder")

            TextField("Message...", text: $viewModel.draftText, axis: .vertical)
                .lineLimit(1...5)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .focused($isComposerFocused)
                .submitLabel(.send)
                .onSubmit {
                    viewModel.send()
                }

            Button {
                viewModel.send()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(viewModel.canSend ? Color.accentColor : Color.gray.opacity(0.4))
            }
            .disabled(!viewModel.canSend)
            .accessibilityLabel("Send Message")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func uploadProgressBar(_ progress: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("Uploading attachment...", systemImage: "arrow.up.doc")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(progress * 100))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: progress)
                .tint(Color.accentColor)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption)
                .foregroundStyle(.primary)
            Spacer()
            Button {
                viewModel.dismissError()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.14))
    }

    private func presentMediaPreview(url: URL, kind: AttachmentKind) {
        // Wait briefly for the picker's modal dismissal before presenting the preview sheet.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            pendingMediaAttachment = PendingMediaAttachment(url: url, kind: kind)
        }
    }

    private func handleImporterResult(_ result: Result<[URL], Error>, kindOverride: AttachmentKind?) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            viewModel.sendAttachment(from: url, kindOverride: kindOverride)
        case .failure(let error):
            viewModel.errorBannerMessage = error.localizedDescription
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool = true) {
        let targetID: AnyHashable? = viewModel.typingBannerText != nil
            ? AnyHashable("typing-indicator")
            : viewModel.messages.last.map { AnyHashable($0.id) }

        guard let targetID else { return }
        if animated {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(targetID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(targetID, anchor: .bottom)
        }
    }
}

private struct MessageBubbleView: View {
    let message: Message
    let isOutgoing: Bool
    let showSenderName: Bool
    let isDownloading: Bool
    let localMediaURL: URL?
    let onAppearAttachment: (MessageAttachment) -> Void
    let onOpenAttachment: (MessageAttachment) -> Void
    let onRetry: () -> Void

    private var showsAttachmentOnlyCaption: Bool {
        guard let attachment = message.attachment else { return false }
        let defaultText = "\(attachment.defaultCaptionPrefix) \(attachment.name)"
        return message.text == defaultText
            || message.text == "📎 \(attachment.name)"
            || message.text == "📁 \(attachment.name)"
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            if isOutgoing {
                Spacer(minLength: 48)
            }

            VStack(alignment: isOutgoing ? .trailing : .leading, spacing: 3) {
                if showSenderName {
                    Text(message.senderName)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                }

                VStack(alignment: .leading, spacing: 8) {
                    if let attachment = message.attachment {
                        Button {
                            onOpenAttachment(attachment)
                        } label: {
                            if attachment.kind == .image || attachment.kind == .video {
                                mediaPreviewCard(attachment)
                            } else {
                                attachmentCard(attachment)
                            }
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            onAppearAttachment(attachment)
                        }
                    }

                    if !showsAttachmentOnlyCaption && !message.text.isEmpty {
                        Text(message.text)
                            .font(.body)
                            .foregroundStyle(isOutgoing ? .white : .primary)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    isOutgoing
                        ? AnyShapeStyle(Color.accentColor.gradient)
                        : AnyShapeStyle(Color(.secondarySystemBackground))
                )
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                HStack(spacing: 4) {
                    Text(message.timestamp, style: .time)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if isOutgoing {
                        statusIcon
                    }
                }
                .padding(.horizontal, 4)

                if isOutgoing && message.status == .failed {
                    Button {
                        onRetry()
                    } label: {
                        Label("Tap to retry", systemImage: "arrow.clockwise")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                }
            }

            if !isOutgoing {
                Spacer(minLength: 48)
            }
        }
    }

    private func mediaPreviewCard(_ attachment: MessageAttachment) -> some View {
        AttachmentMediaPreviewView(
            attachment: attachment,
            localMediaURL: localMediaURL,
            isOutgoing: isOutgoing,
            isDownloading: isDownloading
        )
    }

    private func attachmentCard(_ attachment: MessageAttachment) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isOutgoing ? Color.white.opacity(0.2) : Color.accentColor.opacity(0.14))
                    .frame(width: 40, height: 40)

                if isDownloading {
                    ProgressView()
                        .tint(isOutgoing ? .white : Color.accentColor)
                } else {
                    Image(systemName: attachment.systemImageName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(isOutgoing ? .white : Color.accentColor)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(attachmentTitle(attachment))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isOutgoing ? .white : .primary)
                    .lineLimit(1)

                Text(attachment.subtitleText)
                    .font(.caption2)
                    .foregroundStyle(isOutgoing ? Color.white.opacity(0.8) : .secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Image(systemName: attachment.kind == .audio ? "play.circle" : "arrow.down.circle")
                .font(.body)
                .foregroundStyle(isOutgoing ? Color.white.opacity(0.85) : .secondary)
        }
        .padding(8)
        .background(isOutgoing ? Color.white.opacity(0.12) : Color(.tertiarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func attachmentTitle(_ attachment: MessageAttachment) -> String {
        switch attachment.kind {
        case .audio: return "Voice Note"
        case .image: return "Photo"
        case .video: return "Video"
        case .folder, .file: return attachment.name
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch message.status {
        case .sending:
            Image(systemName: "clock")
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .sent:
            Image(systemName: "checkmark")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        case .delivered:
            HStack(spacing: -3) {
                Image(systemName: "checkmark")
                Image(systemName: "checkmark")
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
        case .read:
            HStack(spacing: -3) {
                Image(systemName: "checkmark")
                Image(systemName: "checkmark")
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Color.accentColor)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.red)
        }
    }
}
