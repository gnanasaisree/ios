import SwiftUI

/// Live chat room showing streaming messages, typing indicators, delivery/read receipts, and composer.
struct ChatRoomView: View {
    @StateObject private var viewModel: ChatRoomViewModel
    @FocusState private var isComposerFocused: Bool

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
                            MessageBubbleView(
                                message: message,
                                isOutgoing: viewModel.isOutgoing(message),
                                showSenderName: viewModel.conversation.isGroup && !viewModel.isOutgoing(message),
                                onRetry: { viewModel.retry(message) }
                            )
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

            Divider()
            composerBar
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                headerTitleView
            }
            ToolbarItem(placement: .topBarTrailing) {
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
    let onRetry: () -> Void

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

                Text(message.text)
                    .font(.body)
                    .foregroundStyle(isOutgoing ? .white : .primary)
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
