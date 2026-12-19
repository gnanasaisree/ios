import SwiftUI

/// S1: the sign-in screen from DESIGN.md / DESCRIPTION.md.
/// White background, app mark, wordmark and tagline, then **Continue with Google**, the only way in.
/// After it: choose a unique username, then onboarding.
struct SignInView: View {
    @StateObject private var viewModel: SignInViewModel
    private let onSignedIn: () -> Void

    init(
        viewModel: @autoclosure @escaping () -> SignInViewModel,
        onSignedIn: @escaping () -> Void = {}
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.onSignedIn = onSignedIn
    }

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 16) {
                PulseAppIcon(size: 72)

                VStack(spacing: 6) {
                    Text("Pulsechat")
                        .font(.largeTitle.weight(.semibold))

                    Text("Let's meet minds, not just profiles.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .accessibilityElement(children: .combine)
            }

            Spacer()

            VStack(spacing: 12) {
                if let error = viewModel.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Button {
                    viewModel.signInWithGoogle()
                } label: {
                    HStack(spacing: 10) {
                        if viewModel.isSigningInWithGoogle {
                            ProgressView().tint(.white)
                        } else {
                            GoogleMark()
                        }
                        Text("Continue with Google")
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .tint(.pulsePurple)
                .disabled(viewModel.isBusy)
            }

            VStack(spacing: 6) {
                Text("Your name and emails stay private. No photos, ever.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Text(AppVersion.displayString)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.top, 20)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 16)
        .background(Color(.systemBackground))
        .tint(.pulsePurple)
        .onChange(of: viewModel.didSignIn) { _, signedIn in
            if signedIn { onSignedIn() }
        }
    }
}

// MARK: - Google mark

/// Placeholder "G" for the Google button. Swap in Google's official logo asset before release
/// (DESIGN.md §6: follow Google's branding guidelines).
private struct GoogleMark: View {
    var body: some View {
        Text("G")
            .font(.system(.headline, design: .rounded).weight(.bold))
            .foregroundStyle(Color.pulsePurple)
            .frame(width: 24, height: 24)
            .background(Color.white, in: Circle())
            .accessibilityHidden(true)
    }
}
