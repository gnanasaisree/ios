import SwiftUI

/// Stand-in for the onboarding screens (S2 to S3b) until they are built.
/// Only reachable when `FeatureFlags.onboardingEnabled` is on.
struct OnboardingPlaceholderView: View {
    let step: OnboardingStep
    let onSignOut: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            ContentUnavailableView(
                "Onboarding \(step.rawValue) of \(OnboardingStep.allCases.count)",
                systemImage: "person.crop.circle.badge.questionmark",
                description: Text("\(step.title) isn't built yet.")
            )

            Button("Sign out", role: .destructive, action: onSignOut)
                .padding(.bottom, 32)
        }
    }
}
