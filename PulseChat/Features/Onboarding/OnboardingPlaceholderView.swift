import SwiftUI

/// Stand-in for the onboarding screens not built yet (S3, S3b).
/// "Skip to the app for now" opens the app without finishing onboarding, until the next sign-out.
struct OnboardingPlaceholderView: View {
    let step: OnboardingStep
    let onBack: () -> Void
    let onSkip: () -> Void
    let onSignOut: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            HStack {
                Button(action: onBack) {
                    Label("Back", systemImage: "chevron.left")
                        .labelStyle(.titleAndIcon)
                }
                .tint(.pulsePurple)
                Spacer()
            }
            .padding(.horizontal)
            .padding(.top, 8)

            ContentUnavailableView(
                "Onboarding \(step.rawValue) of \(OnboardingStep.allCases.count)",
                systemImage: "person.crop.circle.badge.questionmark",
                description: Text("\(step.title) isn't built yet.")
            )

            Button("Skip to the app for now", action: onSkip)
                .buttonStyle(.borderedProminent)
                .tint(.pulsePurple)

            Button("Sign out", role: .destructive, action: onSignOut)
                .padding(.bottom, 32)
        }
    }
}
