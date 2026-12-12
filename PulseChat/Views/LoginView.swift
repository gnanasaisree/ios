import SwiftUI

/// Onboarding/login screen for picking a display nickname and avatar color.
struct LoginView: View {
    @ObservedObject var session: SessionViewModel
    @FocusState private var isNicknameFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: 12) {
                    AvatarView(
                        initials: session.previewInitials,
                        color: Color(hex: session.selectedColorHex),
                        size: 88,
                        showOnlineBadge: true,
                        isOnline: true
                    )
                    .animation(.spring(response: 0.35), value: session.selectedColorHex)

                    Text("PulseChat")
                        .font(.largeTitle.bold())

                    Text("Real-time messaging powered by SwiftUI & Combine")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your Nickname")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        TextField("Enter a display name (min 2 chars)", text: $session.nicknameInput)
                            .textFieldStyle(.plain)
                            .padding(14)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .focused($isNicknameFocused)
                            .onSubmit {
                                if session.canContinue {
                                    session.signIn()
                                }
                            }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Avatar Color")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 14) {
                            ForEach(User.paletteHexes, id: \.self) { hex in
                                Button {
                                    session.selectedColorHex = hex
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex).gradient)
                                        .frame(width: 34, height: 34)
                                        .overlay(
                                            Circle()
                                                .stroke(Color.primary, lineWidth: session.selectedColorHex == hex ? 2.5 : 0)
                                                .padding(-3)
                                        )
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Color \(hex)")
                            }
                        }
                    }
                }
                .padding(20)
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.06), radius: 14, y: 6)

                if let authError = session.authErrorMessage {
                    Text(authError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Button {
                    session.signIn()
                } label: {
                    if session.isSigningIn {
                        ProgressView()
                            .tint(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                    } else {
                        Text("Start Chatting")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 15)
                    }
                }
                .buttonStyle(.borderedProminent)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .disabled(!session.canContinue || session.isSigningIn)

                Spacer()
            }
            .padding(.horizontal, 24)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .onAppear {
                isNicknameFocused = true
            }
        }
    }
}
