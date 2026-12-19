import SwiftUI

/// The main app after onboarding (DESIGN.md §7.11): Match · Chats · Settings, with the unread badge on Chats.
struct MainTabView: View {
    enum Tab: Hashable {
        case match
        case chats
        case settings
    }

    let container: DIContainer
    @ObservedObject var session: SessionViewModel
    let onSignOut: () -> Void

    @State private var selection: Tab = .match
    @StateObject private var chats: ConversationListViewModel

    init(container: DIContainer, session: SessionViewModel, onSignOut: @escaping () -> Void) {
        self.container = container
        self.session = session
        self.onSignOut = onSignOut
        _chats = StateObject(wrappedValue: ConversationListViewModel(chatService: session.chatService))
    }

    var body: some View {
        TabView(selection: $selection) {
            MatchView(viewModel: container.makeMatchViewModel())
                .tabItem { Label("Match", systemImage: "waveform.path.ecg") }
                .tag(Tab.match)

            ConversationListView(session: session, viewModel: chats)
                .tabItem { Label("Chats", systemImage: "bubble.left") }
                .badge(chats.totalUnreadCount)
                .tag(Tab.chats)

            SettingsView(viewModel: container.makeSettingsViewModel(), container: container, onSignOut: onSignOut)
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .tint(.pulsePurple)
    }
}
