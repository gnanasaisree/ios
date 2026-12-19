import SwiftUI

/// "Choose a username", shown once right after Google sign-in, before onboarding.
/// The username is unique and is the user's only, public name.
struct AccountSetupView: View {
    @StateObject private var viewModel: AccountSetupViewModel
    private let onFinished: () -> Void
    private let onSignOut: () -> Void

    @FocusState private var isFieldFocused: Bool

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
                    Text("Pick a unique username. It's the only name anyone will ever see. Your real name and email stay private.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                }

                Section {
                    TextField("Username", text: $viewModel.username)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($isFieldFocused)
                        .submitLabel(.continue)
                        .onSubmit { viewModel.save() }
                } header: {
                    Text("Username")
                } footer: {
                    Text(viewModel.usernameHint)
                        .foregroundStyle(usernameHintColor)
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
                    Button("Use a different Google account", action: onSignOut)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
            .textCase(nil)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Choose a username")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { isFieldFocused = true }
        }
        .tint(.pulsePurple)
        .onChange(of: viewModel.isFinished) { _, finished in
            if finished { onFinished() }
        }
    }

    private var usernameHintColor: Color {
        switch viewModel.usernameStatus {
        case .available: return Color(hex: "#047857")
        case .invalid, .taken: return .red
        case .empty, .checking, .unknown: return .secondary
        }
    }
}
