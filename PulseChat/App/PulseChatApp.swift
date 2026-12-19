import FirebaseCore
import SwiftUI

@main
struct PulseChatApp: App {
    private let container: DIContainer
    @StateObject private var session: SessionViewModel
    @StateObject private var router: AppRouter

    init() {
        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        let container = DIContainer.live()
        let session = SessionViewModel(chatService: container.chatService)
        self.container = container
        _session = StateObject(wrappedValue: session)
        _router = StateObject(wrappedValue: AppRouter(
            session: session,
            authService: container.authService,
            presenceService: container.presenceService
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView(container: container, session: session, router: router)
        }
    }
}

struct RootView: View {
    let container: DIContainer
    @ObservedObject var session: SessionViewModel
    @ObservedObject var router: AppRouter

    var body: some View {
        Group {
            switch router.route {
            case .splash:
                SplashView(viewModel: container.makeSplashViewModel()) { destination in
                    router.finishLaunch(destination)
                }
                .transition(.opacity)
            case .signIn:
                SignInView(
                    viewModel: container.makeSignInViewModel(),
                    onSignedIn: { router.signInSucceeded() }
                )
                    .transition(.opacity)
            case .chooseUsername:
                AccountSetupView(
                    viewModel: container.makeAccountSetupViewModel(),
                    onFinished: { router.usernameChosen() },
                    onSignOut: { router.signOut() }
                )
                .transition(.opacity)
            case .profileSetup:
                LoginView(session: session)
                    .transition(.opacity)
            case .onboarding(.identity):
                IdentityView(
                    viewModel: container.makeIdentityViewModel(),
                    onContinue: { router.identitySaved() },
                    onSignOut: { router.signOut() }
                )
                .transition(.opacity)
            case .onboarding(.interests):
                InterestsView(
                    viewModel: container.makeInterestsViewModel(),
                    onContinue: { router.interestsSaved() },
                    onBack: { router.onboardingBack() }
                )
                .transition(.opacity)
            case .onboarding(.location):
                LocationView(
                    viewModel: container.makeLocationViewModel(),
                    onFinished: { router.locationSaved() },
                    onBack: { router.onboardingBack() }
                )
                .transition(.opacity)
            case .main:
                MainTabView(container: container, session: session, onSignOut: { router.signOut() })
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: router.route)
        .onOpenURL { url in
            // Google sign-in redirects and campus email links (universal links).
            container.authService.handleOpenURL(url)
        }
        .fullScreenCover(item: $session.activeCall) { call in
            if let uid = session.currentUser?.id {
                CallView(
                    call: call,
                    currentUserID: uid,
                    onAnswer: { session.answerActiveCall() },
                    onDecline: { session.declineActiveCall() },
                    onEnd: { session.endActiveCall() }
                )
            }
        }
    }
}
