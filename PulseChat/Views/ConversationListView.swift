import SwiftUI

/// Displays all active chat rooms with live unread counts, typing previews, search, and new chat creation.
struct ConversationListView: View {
    @ObservedObject var session: SessionViewModel
    @StateObject private var viewModel: ConversationListViewModel
    @State private var navigationPath = NavigationPath()
    @State private var isShowingNewChatSheet = false

    init(session: SessionViewModel) {
        self.session = session
        _viewModel = StateObject(wrappedValue: ConversationListViewModel(chatService: session.chatService))
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            VStack(spacing: 0) {
                ConnectionBannerView(state: viewModel.connectionState) {
                    viewModel.reconnectNow()
                }
                .animation(.easeInOut(duration: 0.25), value: viewModel.connectionState)

                filterHeader

                if viewModel.conversations.isEmpty {
                    emptyStateView
                } else {
                    List {
                        ForEach(viewModel.conversations) { conversation in
                            NavigationLink(value: conversation) {
                                ConversationRowView(conversation: conversation)
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                if conversation.unreadCount > 0 {
                                    Button {
                                        viewModel.markAsRead(conversation)
                                    } label: {
                                        Label("Read", systemImage: "envelope.open")
                                    }
                                    .tint(.blue)
                                }
                            }
                            .contextMenu {
                                Button {
                                    viewModel.startCall(in: conversation, type: .audio)
                                } label: {
                                    Label("Voice Call", systemImage: "phone.fill")
                                }

                                Button {
                                    viewModel.startCall(in: conversation, type: .video)
                                } label: {
                                    Label("Video Call", systemImage: "video.fill")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Messages")
            .searchable(text: $viewModel.searchQuery, prompt: "Search conversations or people")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        if let user = session.currentUser {
                            Label("Signed in as \(user.displayName)", systemImage: "person.circle")
                        }
                        Label(appVersionLabel, systemImage: "info.circle")
                        if !viewModel.connectionState.isConnected {
                            Button {
                                viewModel.reconnectNow()
                            } label: {
                                Label("Reconnect Now", systemImage: "arrow.clockwise")
                            }
                        }
                        Divider()
                        Button(role: .destructive) {
                            session.signOut()
                        } label: {
                            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    } label: {
                        if let user = session.currentUser {
                            AvatarView(
                                initials: user.initials,
                                color: user.avatarColor,
                                size: 32,
                                showOnlineBadge: true,
                                isOnline: viewModel.connectionState.isConnected
                            )
                        }
                    }
                }

                ToolbarItem(placement: .principal) {
                    ConnectionPillView(state: viewModel.connectionState) {
                        if !viewModel.connectionState.isConnected {
                            viewModel.reconnectNow()
                        }
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingNewChatSheet = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("New Conversation")
                }
            }
            .navigationDestination(for: Conversation.self) { conversation in
                if let userID = session.currentUser?.id {
                    ChatRoomView(
                        conversation: conversation,
                        currentUserID: userID,
                        chatService: session.chatService
                    )
                }
            }
            .sheet(isPresented: $isShowingNewChatSheet) {
                NewConversationSheet(availableUsers: viewModel.availableUsers) { title, participants, isGroup in
                    let created = viewModel.createConversation(
                        title: title,
                        participants: participants,
                        isGroup: isGroup
                    )
                    navigationPath.append(created)
                }
            }
        }
    }

    private var appVersionLabel: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "2"
        return "PulseChat v\(version) (\(build))"
    }

    private var filterHeader: some View {
        HStack {
            Picker("Filter", selection: $viewModel.showUnreadOnly) {
                Text("All").tag(false)
                Text(viewModel.totalUnreadCount > 0 ? "Unread (\(viewModel.totalUnreadCount))" : "Unread")
                    .tag(true)
            }
            .pickerStyle(.segmented)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.systemBackground))
    }

    private var emptyStateView: some View {
        ContentUnavailableView(
            viewModel.showUnreadOnly
                ? "No Unread Chats"
                : (viewModel.searchQuery.isEmpty ? "No Conversations Yet" : "No Matching Conversations"),
            systemImage: "bubble.left.and.bubble.right",
            description: Text(
                viewModel.showUnreadOnly
                    ? "You're all caught up across every room."
                    : (viewModel.searchQuery.isEmpty
                        ? "Tap the compose button in the top right to start a real-time chat."
                        : "Try a different search term or start a new conversation.")
            )
        )
    }
}

private struct ConversationRowView: View {
    let conversation: Conversation

    var body: some View {
        HStack(spacing: 14) {
            AvatarView(
                initials: conversation.initials,
                color: conversation.avatarColor,
                size: 50,
                showOnlineBadge: true,
                isOnline: conversation.hasOnlineParticipant
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(conversation.title)
                        .font(.headline)
                        .lineLimit(1)

                    Spacer()

                    if let date = conversation.lastMessage?.timestamp {
                        Text(date, style: .time)
                            .font(.caption)
                            .foregroundStyle(conversation.unreadCount > 0 ? Color.accentColor : Color.secondary)
                    }
                }

                HStack(alignment: .center, spacing: 8) {
                    if let typing = conversation.typingSummary {
                        Text(typing)
                            .font(.subheadline.italic())
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                    } else if let last = conversation.lastMessage {
                        Text(conversation.isGroup ? "\(last.senderName): \(last.text)" : last.text)
                            .font(.subheadline)
                            .foregroundStyle(conversation.unreadCount > 0 ? .primary : .secondary)
                            .fontWeight(conversation.unreadCount > 0 ? .medium : .regular)
                            .lineLimit(2)
                    } else {
                        Text("No messages yet")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if conversation.unreadCount > 0 {
                        Text("\(conversation.unreadCount)")
                            .font(.caption2.bold())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.accentColor, in: Capsule())
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

private struct NewConversationSheet: View {
    @Environment(\.dismiss) private var dismiss
    let availableUsers: [User]
    let onCreate: (String, [User], Bool) -> Void

    @State private var isGroup = false
    @State private var roomTitle = ""
    @State private var selectedUserIDs: Set<String> = []

    private var selectedUsers: [User] {
        availableUsers.filter { selectedUserIDs.contains($0.id) }
    }

    private var canCreate: Bool {
        if isGroup {
            return !roomTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return selectedUsers.count == 1
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Group Room", isOn: $isGroup)
                        .onChange(of: isGroup) { _, groupEnabled in
                            if !groupEnabled, selectedUserIDs.count > 1, let first = selectedUserIDs.first {
                                selectedUserIDs = [first]
                            }
                        }

                    if isGroup {
                        TextField("Room Name (e.g. Project Sync)", text: $roomTitle)
                    }
                }

                Section(header: Text(isGroup ? "Select Members" : "Select Person")) {
                    if availableUsers.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("No other signed-in users found yet")
                                .font(.subheadline.weight(.medium))
                            Text("Sign in from another simulator or device to chat 1-on-1, or toggle Group Room above to create a room.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else {
                        ForEach(availableUsers) { user in
                            Button {
                                toggleSelection(for: user)
                            } label: {
                                HStack(spacing: 12) {
                                    AvatarView(
                                        initials: user.initials,
                                        color: user.avatarColor,
                                        size: 36,
                                        showOnlineBadge: true,
                                        isOnline: user.isOnline
                                    )

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(user.displayName)
                                            .foregroundStyle(.primary)
                                            .font(.body)
                                        Text(user.isOnline ? "Online" : "Offline")
                                            .font(.caption)
                                            .foregroundStyle(user.isOnline ? .green : .secondary)
                                    }

                                    Spacer()

                                    if selectedUserIDs.contains(user.id) {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Color.accentColor)
                                    } else {
                                        Image(systemName: "circle")
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("New Conversation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(roomTitle, selectedUsers, isGroup)
                        dismiss()
                    }
                    .disabled(!canCreate)
                }
            }
        }
    }

    private func toggleSelection(for user: User) {
        if isGroup {
            if selectedUserIDs.contains(user.id) {
                selectedUserIDs.remove(user.id)
            } else {
                selectedUserIDs.insert(user.id)
            }
        } else {
            selectedUserIDs = [user.id]
        }
    }
}
