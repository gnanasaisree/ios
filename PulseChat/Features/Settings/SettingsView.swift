import SwiftUI

/// S12 "Settings" (DESCRIPTION.md screen 12, DESIGN.md §7.4): a grouped list with You, Privacy and Account.
struct SettingsView: View {
    @StateObject private var viewModel: SettingsViewModel
    private let container: DIContainer
    private let onSignOut: () -> Void

    @State private var isConfirmingSignOut = false
    @State private var isConfirmingDelete = false

    init(
        viewModel: @autoclosure @escaping () -> SettingsViewModel,
        container: DIContainer,
        onSignOut: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.container = container
        self.onSignOut = onSignOut
    }

    var body: some View {
        NavigationStack {
            List {
                youSection
                privacySection
                accountSection
                aboutSection
            }
            .listStyle(.insetGrouped)
            .textCase(nil)
            .navigationTitle("Settings")
            .disabled(viewModel.isDeleting)
            .overlay {
                if viewModel.isDeleting {
                    ProgressView("Deleting your account…")
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .onAppear { viewModel.load() }
        }
        .tint(.pulsePurple)
        .onChange(of: viewModel.isAccountDeleted) { _, deleted in
            if deleted { onSignOut() }
        }
    }

    // MARK: - You

    private var youSection: some View {
        Section {
            NavigationLink {
                UsernameDetailView(username: viewModel.username)
            } label: {
                LabeledContent("Username", value: viewModel.username)
            }

            NavigationLink {
                InterestsEditView(container: container)
            } label: {
                Text("Interests and icebreaker")
            }

            LabeledContent("Campus") {
                if viewModel.isCampusVerified {
                    Label("Verified", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.pulseSuccessText)
                } else {
                    Text("Coming soon")
                        .foregroundStyle(.tertiary)
                }
            }

            NavigationLink {
                MatchPreferencesView(viewModel: container.makeMatchPreferencesViewModel())
            } label: {
                LabeledContent {
                    Label("Private", systemImage: "lock.fill")
                        .labelStyle(.titleAndIcon)
                } label: {
                    Text("Match preferences")
                }
            }
        } header: {
            Text("You")
        }
    }

    // MARK: - Privacy

    private var privacySection: some View {
        Section {
            Toggle("Show approximate distance", isOn: binding(\.showDistance, viewModel.setShowDistance))
            Toggle("Typing indicators", isOn: binding(\.typingIndicators, viewModel.setTypingIndicators))
            Toggle("Read receipts", isOn: binding(\.readReceipts, viewModel.setReadReceipts))

            NavigationLink {
                RequestsFromView(
                    selection: viewModel.settings.requestsFrom,
                    isCampusVerified: viewModel.isCampusVerified,
                    onSelect: viewModel.setRequestsFrom
                )
            } label: {
                LabeledContent("Requests from", value: viewModel.settings.requestsFrom.title)
            }
        } header: {
            Text("Privacy")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Distance is always approximate, like \u{201C}~3 km away\u{201D}. With typing indicators or read receipts off, you won't see them from others either.")
                if let error = viewModel.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
    }

    // MARK: - Account

    private var accountSection: some View {
        Section {
            NavigationLink {
                BlockedPeopleView(viewModel: container.makeBlockedPeopleViewModel())
            } label: {
                LabeledContent("Blocked people", value: viewModel.blockedText)
            }

            Button("Sign out") {
                isConfirmingSignOut = true
            }
            .confirmationDialog("Sign out of Pulsechat?", isPresented: $isConfirmingSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive, action: onSignOut)
                Button("Cancel", role: .cancel) {}
            }

            Button("Delete account", role: .destructive) {
                isConfirmingDelete = true
            }
            .alert("Delete your account?", isPresented: $isConfirmingDelete) {
                Button("Delete", role: .destructive) { viewModel.deleteAccount() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your profile, interests and settings are deleted. Your username stays reserved and can't be used again. You'll confirm with Google first.")
            }
        } header: {
            Text("Account")
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: AppVersion.displayString)
        }
    }

    /// A toggle binding that reads from the saved settings and saves through the view model.
    private func binding(_ keyPath: KeyPath<PrivacySettings, Bool>, _ set: @escaping (Bool) -> Void) -> Binding<Bool> {
        Binding(get: { viewModel.settings[keyPath: keyPath] }, set: set)
    }
}

// MARK: - Username

struct UsernameDetailView: View {
    let username: String

    var body: some View {
        List {
            Section {
                LabeledContent("Username", value: username)
            } footer: {
                Text("Your username is the only name anyone sees. It can't be changed.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Username")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Interests

/// S3 in editing mode; goes back to Settings after saving.
struct InterestsEditView: View {
    let container: DIContainer
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        InterestsView(
            viewModel: container.makeInterestsViewModel(),
            isEditing: true,
            onContinue: { dismiss() }
        )
    }
}

// MARK: - Match preferences

struct MatchPreferencesView: View {
    @StateObject private var viewModel: MatchPreferencesViewModel
    @Environment(\.dismiss) private var dismiss

    init(viewModel: @autoclosure @escaping () -> MatchPreferencesViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel())
    }

    var body: some View {
        Form {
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

            if let km = viewModel.distanceKm {
                Section {
                    Slider(
                        value: Binding(
                            get: { viewModel.distanceIndex ?? 0 },
                            set: { viewModel.distanceIndex = $0 }
                        ),
                        in: 0...Double(viewModel.distanceOptions.count - 1),
                        step: 1
                    ) {
                        Text("Show people within")
                    } minimumValueLabel: {
                        Text("\(viewModel.distanceOptions.first ?? 0) km").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("\(viewModel.distanceOptions.last ?? 0) km").font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityValue("\(km) kilometres")
                } header: {
                    HStack {
                        Text("Show people within")
                        Spacer()
                        Text("\(km) km")
                            .monospacedDigit()
                            .foregroundStyle(Color.pulsePurple)
                    }
                } footer: {
                    Text("Used only for matching on Nearby.")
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
                            Text("Save")
                        }
                    }
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .buttonBorderShape(.roundedRectangle(radius: 14))
                .disabled(!viewModel.canSave)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } footer: {
                if let error = viewModel.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
        .textCase(nil)
        .disabled(viewModel.isLoading)
        .overlay {
            if viewModel.isLoading { ProgressView() }
        }
        .navigationTitle("Match preferences")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: viewModel.distanceKm)
        .onChange(of: viewModel.isSaved) { _, saved in
            if saved { dismiss() }
        }
    }
}

// MARK: - Requests from

struct RequestsFromView: View {
    @State var selection: RequestsFrom
    let isCampusVerified: Bool
    let onSelect: (RequestsFrom) -> Void

    var body: some View {
        List {
            Section {
                ForEach(RequestsFrom.allCases, id: \.self) { option in
                    let isAvailable = option != .campus || isCampusVerified
                    Button {
                        selection = option
                        onSelect(option)
                    } label: {
                        HStack {
                            Text(option.title)
                                .foregroundStyle(isAvailable ? Color.primary : Color.secondary)
                            Spacer()
                            if option == selection {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Color.pulsePurple)
                            }
                        }
                    }
                    .disabled(!isAvailable)
                    .accessibilityAddTraits(option == selection ? .isSelected : [])
                }
            } footer: {
                Text(isCampusVerified
                     ? "Who can send you a message request."
                     : "My campus only needs a verified college email.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Requests from")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Blocked people

struct BlockedPeopleView: View {
    @StateObject private var viewModel: BlockedPeopleViewModel

    init(viewModel: @autoclosure @escaping () -> BlockedPeopleViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel())
    }

    var body: some View {
        List {
            ForEach(viewModel.people) { person in
                HStack {
                    Text(person.username)
                    Spacer()
                    Button("Unblock") { viewModel.unblock(person) }
                        .buttonStyle(.borderless)
                }
            }
            if let error = viewModel.errorMessage {
                Label(error, systemImage: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if viewModel.isLoading {
                ProgressView()
            } else if viewModel.people.isEmpty {
                ContentUnavailableView(
                    "No one blocked",
                    systemImage: "hand.raised",
                    description: Text("People you block can't send you requests or match with you.")
                )
            }
        }
        .navigationTitle("Blocked people")
        .navigationBarTitleDisplayMode(.inline)
    }
}
