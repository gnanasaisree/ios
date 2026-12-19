import SwiftUI

/// "Create account": username, email and password, as a native grouped form (DESIGN.md §7.4).
/// On success the app signs in and moves on by itself.
struct CreateAccountView: View {
    @StateObject private var viewModel: CreateAccountViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: @autoclosure @escaping () -> CreateAccountViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel())
    }

    var body: some View {
        NavigationStack {
            Form {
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

                Section {
                    TextField("you@gmail.com", text: $viewModel.email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Email")
                } footer: {
                    Text("Used to sign in and reset your password. Never shown to anyone.")
                }

                Section {
                    passwordField("At least \(FirebaseAuthService.minimumPasswordLength) characters", text: $viewModel.password)
                    passwordField("Confirm password", text: $viewModel.confirmPassword)
                        .submitLabel(.join)
                        .onSubmit { viewModel.createAccount() }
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
                    } else if let error = viewModel.errorMessage {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Button {
                        viewModel.createAccount()
                    } label: {
                        Group {
                            if viewModel.isCreating {
                                ProgressView().tint(.white)
                            } else {
                                Text("Create account")
                            }
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .disabled(!viewModel.canCreate || viewModel.isCreating)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .textCase(nil)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Create account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .tint(.pulsePurple)
        .interactiveDismissDisabled(viewModel.isCreating)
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
