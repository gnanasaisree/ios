import SwiftUI

/// "Finish setting up": shown once after signing up with Google.
/// The user picks a unique username and a password, so they can also sign in with
/// their username or email. A native grouped form, like Create account (DESIGN.md §7.4).
struct AccountSetupView: View {
    @StateObject private var viewModel: AccountSetupViewModel
    private let onFinished: () -> Void
    private let onSignOut: () -> Void

    init(
        viewModel: @autoclosure @escaping () -> AccountSetupViewModel,
        onFinished: @escaping () -> Void,
        onSignOut: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.onFinished = onFinished
        self.onSignOut = onSignOut
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Pick a username and a password. You can then sign in with Google, or with your username or email and this password.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                }

                if viewModel.needs.needsUsername {
                    Section {
                        TextField("Username", text: $viewModel.username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } header: {
                        Text("Username")
                    } footer: {
                        if let hint = viewModel.usernameHint {
                            Text(hint).foregroundStyle(usernameHintColor)
                        }
                    }
                }

                if viewModel.needs.needsPassword {
                    Section {
                        LabeledContent("Email", value: viewModel.email)

                        passwordField("At least \(FirebaseAuthService.minimumPasswordLength) characters", text: $viewModel.password)
                        passwordField("Confirm password", text: $viewModel.confirmPassword)
                            .submitLabel(.done)
                            .onSubmit { viewModel.save() }
                    } header: {
                        HStack {
                            Text("Password")
                            Spacer()
                            Button(viewModel.isPasswordVisible ? "Hide" : "Show") {
                                viewModel.isPasswordVisible.toggle()
                            }
                            .font(.footnote)
                        }
                    } footer: {
                        if let hint = viewModel.passwordHint {
                            Text(hint).foregroundStyle(.red)
                        } else {
                            Text("Your email stays private. It's never shown to anyone.")
                        }
                    }
                }

                Section {
                    Button {
                        viewModel.save()
                    } label: {
                        Group {
                            if viewModel.isSaving {
                                ProgressView().tint(.white)
                            } else {
                                Text("Continue")
                            }
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .disabled(!viewModel.canContinue || viewModel.isSaving)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } footer: {
                    if let error = viewModel.errorMessage {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button("Use a different account", action: onSignOut)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
            .textCase(nil)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Finish setting up")
            .navigationBarTitleDisplayMode(.inline)
        }
        .tint(.pulsePurple)
        .onChange(of: viewModel.isFinished) { _, finished in
            if finished { onFinished() }
        }
    }

    @ViewBuilder
    private func passwordField(_ placeholder: String, text: Binding<String>) -> some View {
        Group {
            if viewModel.isPasswordVisible {
                TextField(placeholder, text: text)
            } else {
                SecureField(placeholder, text: text)
            }
        }
        .textContentType(.newPassword)
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    }

    private var usernameHintColor: Color {
        switch viewModel.usernameStatus {
        case .available: return .green
        case .invalid, .taken: return .red
        case .empty, .checking, .unknown: return .secondary
        }
    }
}
