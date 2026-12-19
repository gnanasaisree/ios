import SwiftUI

/// S3 "Interests" (onboarding 2 of 3), per DESCRIPTION.md and DESIGN.md §7.2:
/// interest chips (3 or 4) with a counter, an icebreaker prompt menu and a 100-character answer.
/// `isEditing`: opened from Settings inside its navigation stack, with Save instead of the step counter.
struct InterestsView: View {
    @StateObject private var viewModel: InterestsViewModel
    private let isEditing: Bool
    private let onContinue: () -> Void
    private let onBack: () -> Void

    @FocusState private var isAnswerFocused: Bool

    init(
        viewModel: @autoclosure @escaping () -> InterestsViewModel,
        isEditing: Bool = false,
        onContinue: @escaping () -> Void,
        onBack: @escaping () -> Void = {}
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.isEditing = isEditing
        self.onContinue = onContinue
        self.onBack = onBack
    }

    var body: some View {
        Group {
            if isEditing {
                content
            } else {
                NavigationStack { content }
            }
        }
        .tint(.pulsePurple)
        .sensoryFeedback(.selection, trigger: viewModel.selected)
        .sensoryFeedback(.warning, trigger: viewModel.limitHitCount)
        .sensoryFeedback(.selection, trigger: viewModel.promptID)
        .onChange(of: viewModel.isFinished) { _, finished in
            if finished { onContinue() }
        }
    }

    private var content: some View {
            Form {
                interestsSection
                icebreakerSection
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
            .navigationTitle(isEditing ? "Interests and icebreaker" : "Interests")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !isEditing {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: onBack) {
                            Label("Back", systemImage: "chevron.left")
                                .labelStyle(.titleAndIcon)
                        }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Text("2 of 3")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Step 2 of 3")
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { isAnswerFocused = false }
                }
            }
    }

    // MARK: - Sections

    private var interestsSection: some View {
        Section {
            FlowLayout(spacing: 8) {
                ForEach(viewModel.interests, id: \.self) { interest in
                    PulseChip(title: interest, isSelected: viewModel.isSelected(interest)) {
                        viewModel.toggle(interest)
                    }
                }
            }
            .padding(.vertical, 6)
        } header: {
            HStack {
                Text("Pick 3 or 4")
                Spacer()
                Text(viewModel.counterText)
                    .monospacedDigit()
                    .foregroundStyle(viewModel.selected.count >= 3 ? Color.pulsePurple : .secondary)
                    .accessibilityLabel("\(viewModel.selected.count) of 4 picked")
            }
        } footer: {
            Text("Shown on your match card. Shared interests help start the chat.")
        }
    }

    private var icebreakerSection: some View {
        Section {
            Picker("Prompt", selection: $viewModel.promptID) {
                Text("Choose").tag(String?.none)
                ForEach(viewModel.prompts) { prompt in
                    Text(prompt.text).tag(String?.some(prompt.id))
                }
            }
            .pickerStyle(.menu)

            VStack(alignment: .trailing, spacing: 4) {
                TextField(
                    viewModel.selectedPrompt?.text ?? "Your answer",
                    text: $viewModel.answer,
                    axis: .vertical
                )
                .lineLimit(3...5)
                .focused($isAnswerFocused)
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(viewModel.answerCounterText)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("\(viewModel.answer.count) of 100 characters")
            }
            .padding(.vertical, 4)
        } header: {
            Text("Icebreaker")
        } footer: {
            Text("Shown with your username. It's what people reply to first.")
        }
    }

    private var continueSection: some View {
        Section {
            Button {
                isAnswerFocused = false
                viewModel.save()
            } label: {
                Group {
                    if viewModel.isSaving {
                        ProgressView().tint(.white)
                    } else {
                        Text(isEditing ? "Save" : "Continue")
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
}
