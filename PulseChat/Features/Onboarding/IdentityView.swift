import SwiftUI

/// S2 "Your identity" (onboarding 1 of 3), per DESCRIPTION.md and DESIGN.md §7.4:
/// a native grouped form with the public handle, then private age, "I am" and "Show me",
/// then campus email, then Continue.
struct IdentityView: View {
    @StateObject private var viewModel: IdentityViewModel
    private let onContinue: () -> Void
    private let onSignOut: () -> Void

    @State private var isConfirmingSignOut = false
    @State private var shuffleCount = 0

    init(
        viewModel: @autoclosure @escaping () -> IdentityViewModel,
        onContinue: @escaping () -> Void,
        onSignOut: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.onContinue = onContinue
        self.onSignOut = onSignOut
    }

    var body: some View {
        NavigationStack {
            Form {
                handleSection
                privateSection
                campusSection
                continueSection
            }
            .textCase(nil)
            .scrollDismissesKeyboard(.interactively)
            .disabled(viewModel.isLoading)
            .overlay {
                if viewModel.isLoading {
                    ProgressView()
                }
            }
            .navigationTitle("Your identity")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isConfirmingSignOut = true
                    } label: {
                        Label("Back", systemImage: "chevron.left")
                            .labelStyle(.titleAndIcon)
                    }
                    .confirmationDialog(
                        "Go back to sign in?",
                        isPresented: $isConfirmingSignOut,
                        titleVisibility: .visible
                    ) {
                        Button("Sign out", role: .destructive, action: onSignOut)
                        Button("Stay", role: .cancel) {}
                    } message: {
                        Text("You'll be signed out. What you've entered here isn't saved until you tap Continue.")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Text("1 of 3")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Step 1 of 3")
                }
            }
        }
        .tint(.pulsePurple)
        .sensoryFeedback(.selection, trigger: shuffleCount)
        .sensoryFeedback(.selection, trigger: viewModel.gender)
        .sensoryFeedback(.selection, trigger: viewModel.showMe)
        .onChange(of: viewModel.isFinished) { _, finished in
            if finished { onContinue() }
        }
    }

    // MARK: - Sections

    private var handleSection: some View {
        Section {
            HStack {
                TextField("Handle", text: $viewModel.handle)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.body.weight(.medium))

                Button {
                    viewModel.shuffle()
                    shuffleCount += 1
                } label: {
                    Image(systemName: "shuffle")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("New random handle")
            }
        } header: {
            Text("Handle")
        } footer: {
            Text(viewModel.handleHint)
                .foregroundStyle(handleHintColor)
        }
    }

    private var privateSection: some View {
        Section {
            Picker("Age", selection: $viewModel.age) {
                Text("Select").tag(Int?.none)
                ForEach(IdentityViewModel.ageRange, id: \.self) { age in
                    Text("\(age)").tag(Int?.some(age))
                }
            }
            .pickerStyle(.menu)

            VStack(alignment: .leading, spacing: 8) {
                Text("I am")
                Picker("I am", selection: $viewModel.gender) {
                    ForEach(Gender.allCases, id: \.self) { gender in
                        Text(gender.title).tag(Gender?.some(gender))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 8) {
                Text("Show me")
                Picker("Show me", selection: $viewModel.showMe) {
                    ForEach(ShowMe.allCases, id: \.self) { option in
                        Text(option.title).tag(ShowMe?.some(option))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(.vertical, 4)
        } header: {
            Label("Private, used only for matching", systemImage: "lock.fill")
        } footer: {
            Text("Never shown on your chats or to anyone. 18+ only.")
        }
    }

    private var campusSection: some View {
        Section {
            LabeledContent {
                Text("Coming soon")
                    .foregroundStyle(.tertiary)
            } label: {
                Label("College email", systemImage: "graduationcap")
            }
            .foregroundStyle(.secondary)
        } header: {
            Text("Campus")
        } footer: {
            Text("Unlocks My Campus mode. Your email is never shown.")
        }
    }

    private var continueSection: some View {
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
    }

    private var handleHintColor: Color {
        switch viewModel.handleStatus {
        case .available: return Color(hex: "#047857")
        case .invalid, .taken: return .red
        case .empty, .checking, .unknown: return .secondary
        }
    }
}
