import FirebaseCore
import SwiftUI

@main
struct PulseChatApp: App {
    @StateObject private var session: SessionViewModel

    init() {
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        let firebaseService = FirebaseChatService()
        _session = StateObject(wrappedValue: SessionViewModel(chatService: firebaseService))
    }

    var body: some Scene {
        WindowGroup {
            RootView(session: session)
        }
    }
}

struct RootView: View {
    @ObservedObject var session: SessionViewModel

    var body: some View {
        Group {
            if session.currentUser != nil {
                ConversationListView(session: session)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            } else {
                LoginView(session: session)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: session.currentUser != nil)
    }
}
