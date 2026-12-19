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
        _router = StateObject(wrappedValue: AppRouter(session: session, authService: container.authService))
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
                SplashView(viewModel: container.makeSplashViewModel(skipOnboarding: router.isSkippingOnboarding)) { destination in
                    router.finishLaunch(destination)
                }
                .transition(.opacity)
            case .signIn:
                SignInView(
                    viewModel: container.makeSignInViewModel(),
                    makeCreateAccountViewModel: container.makeCreateAccountViewModel,
                    onSignedIn: { router.signInSucceeded() }
                )
                    .transition(.opacity)
            case .verifyEmail:
                VerifyEmailView(
                    viewModel: container.makeVerifyEmailViewModel(),
                    onVerified: { router.emailVerified() },
                    onSignOut: { router.signOut() }
                )
                .transition(.opacity)
            case .accountSetup(let needs):
                AccountSetupView(
                    viewModel: container.makeAccountSetupViewModel(needs: needs),
                    onFinished: { router.accountSetupFinished() },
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
            case .onboarding(let step):
                OnboardingPlaceholderView(
                    step: step,
                    onBack: { router.onboardingBack() },
                    onSkip: { router.skipOnboardingForNow() },
                    onSignOut: { router.signOut() }
                )
                .transition(.opacity)
            case .main:
                ConversationListView(session: session)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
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
