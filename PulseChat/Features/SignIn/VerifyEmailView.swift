import SwiftUI

/// "Verify your email": shown after Create account. Onboarding unlocks once the link in the email is tapped.
/// Same layout as S1: white background, centered mark and copy, actions at the bottom.
struct VerifyEmailView: View {
    @StateObject private var viewModel: VerifyEmailViewModel
    @Environment(\.scenePhase) private var scenePhase

    private let onVerified: () -> Void
    private let onSignOut: () -> Void

    init(
        viewModel: @autoclosure @escaping () -> VerifyEmailViewModel,
        onVerified: @escaping () -> Void,
        onSignOut: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.onVerified = onVerified
        self.onSignOut = onSignOut
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 16) {
                Image(systemName: "envelope.badge")
                    .font(.system(size: 34, weight: .medium))
                    .foregroundStyle(Color.pulsePurple)
                    .frame(width: 72, height: 72)
                    .background(Color.pulsePurple.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text("Verify your email")
                        .font(.title2.weight(.semibold))

                    Text("We sent a link to **\(viewModel.email)**. Tap it, then come back here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }

            Spacer()

            VStack(spacing: 12) {
                if let message = viewModel.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(viewModel.isError ? Color.red : Color.secondary)
                        .multilineTextAlignment(.center)
                }

                OpenMailAppButton(email: viewModel.email)

                Button {
                    viewModel.checkVerified()
                } label: {
                    Group {
                        if viewModel.isChecking {
                            ProgressView()
                        } else {
                            Text("I've verified")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .disabled(viewModel.isChecking)

                Button {
                    viewModel.resend()
                } label: {
                    Text(viewModel.resendCooldown > 0
                         ? "Resend email in \(viewModel.resendCooldown)s"
                         : "Resend email")
                        .font(.body.weight(.medium))
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderless)
                .disabled(!viewModel.canResend)
            }

            Button("Use a different account", action: onSignOut)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
                .padding(.top, 12)
                .padding(.bottom, 8)
        }
        .padding(.horizontal, 16)
        .background(Color(.systemBackground))
        .tint(.pulsePurple)
        .onChange(of: scenePhase) { _, phase in
            // Coming back from the Mail app: check without making the user tap.
            if phase == .active { viewModel.checkVerified(quietly: true) }
        }
        .onChange(of: viewModel.isVerified) { _, verified in
            if verified { onVerified() }
        }
    }
}
