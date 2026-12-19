import SwiftUI

/// S1: the original sign-in screen from DESIGN.md / DESCRIPTION.md.
/// White background, app mark, wordmark and tagline, then two ways in:
/// **Continue with Google** (primary) and **Sign in with email or username** (text button),
/// which opens `EmailSignInView`.
struct SignInView: View {
    @StateObject private var viewModel: SignInViewModel
    private let makeCreateAccountViewModel: () -> CreateAccountViewModel
    private let onSignedIn: () -> Void

    @State private var isShowingEmailSignIn = false

    init(
        viewModel: @autoclosure @escaping () -> SignInViewModel,
        makeCreateAccountViewModel: @escaping () -> CreateAccountViewModel,
        onSignedIn: @escaping () -> Void = {}
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.makeCreateAccountViewModel = makeCreateAccountViewModel
        self.onSignedIn = onSignedIn
    }

    var body: some View {
        NavigationStack {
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
                    if let error = viewModel.errorMessage, !isShowingEmailSignIn {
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

                    Button {
                        viewModel.errorMessage = nil
                        isShowingEmailSignIn = true
                    } label: {
                        Text("Sign in with email or username")
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderless)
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
            .navigationDestination(isPresented: $isShowingEmailSignIn) {
                EmailSignInView(
                    viewModel: viewModel,
                    makeCreateAccountViewModel: makeCreateAccountViewModel
                )
            }
            .onChange(of: isShowingEmailSignIn) { _, _ in
                viewModel.errorMessage = nil
            }
        }
        .tint(.pulsePurple)
        .onChange(of: viewModel.didSignIn) { _, signedIn in
            if signedIn { onSignedIn() }
        }
    }
}

// MARK: - Email or username

/// Sign in with an email (or Gmail) address or a username, plus a password.
/// A native grouped form, per DESIGN.md §7.4.
struct EmailSignInView: View {
    @ObservedObject var viewModel: SignInViewModel
    let makeCreateAccountViewModel: () -> CreateAccountViewModel

    @State private var isShowingCreateAccount = false
    @State private var isShowingReset = false
    @FocusState private var focusedField: Field?

    private enum Field {
        case identifier
        case password
    }

    var body: some View {
        Form {
            Section {
                TextField("Email or username", text: $viewModel.identifier)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .identifier)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .password }

                HStack {
                    Group {
                        if viewModel.isPasswordVisible {
                            TextField("Password", text: $viewModel.password)
                        } else {
                            SecureField("Password", text: $viewModel.password)
                        }
                    }
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focusedField, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { viewModel.signIn() }

                    Button {
                        viewModel.isPasswordVisible.toggle()
                    } label: {
                        Image(systemName: viewModel.isPasswordVisible ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(viewModel.isPasswordVisible ? "Hide password" : "Show password")
                }
            } footer: {
                if let error = viewModel.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                } else {
                    Text("Use the email or Gmail address you signed up with, or your username.")
                }
            }

            Section {
                Button {
                    viewModel.signIn()
                } label: {
                    Group {
                        if viewModel.isSigningIn {
                            ProgressView().tint(.white)
                        } else {
                            Text("Sign in")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .disabled(!viewModel.canContinue || viewModel.isBusy)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section {
                Button("Forgot password?") {
                    viewModel.prepareReset()
                    isShowingReset = true
                }
                Button("Create account") {
                    isShowingCreateAccount = true
                }
            }
            .disabled(viewModel.isBusy)
        }
        .navigationTitle("Sign in")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .onAppear { focusedField = .identifier }
        .sheet(isPresented: $isShowingReset) {
            ForgotPasswordSheet(viewModel: viewModel)
        }
        .sheet(isPresented: $isShowingCreateAccount) {
            CreateAccountView(viewModel: makeCreateAccountViewModel())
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

// MARK: - Forgot password

private struct ForgotPasswordSheet: View {
    @ObservedObject var viewModel: SignInViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                switch viewModel.resetState {
                case .editing, .sending:
                    Section {
                        TextField("Email or username", text: $viewModel.resetIdentifier)
                            .keyboardType(.emailAddress)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.send)
                            .onSubmit { viewModel.sendReset() }
                    } footer: {
                        if let error = viewModel.resetErrorMessage {
                            Text(error).foregroundStyle(.red)
                        } else {
                            Text("We'll send a link to reset your password.")
                        }
                    }

                    Section {
                        Button {
                            viewModel.sendReset()
                        } label: {
                            Group {
                                if viewModel.resetState == .sending {
                                    ProgressView().tint(.white)
                                } else {
                                    Text("Send reset link")
                                }
                            }
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .buttonBorderShape(.roundedRectangle(radius: 14))
                        .disabled(!viewModel.canSendReset)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }

                case .sent:
                    Section {
                        Label("Check your inbox", systemImage: "envelope.open")
                            .font(.headline)
                    } footer: {
                        Text("If there's an account for \(viewModel.resetIdentifier), we've sent it a link to reset the password.")
                    }

                    Section {
                        OpenMailAppButton(
                            email: viewModel.resetIdentifier.contains("@") ? viewModel.resetIdentifier : nil
                        )
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }
            }
            .navigationTitle("Reset password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(viewModel.resetState == .sent ? "Done" : "Cancel") { dismiss() }
                }
            }
        }
        .tint(.pulsePurple)
        .presentationDetents([.medium, .large])
    }
}

