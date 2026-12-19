import SwiftUI

/// S3b "Location" (onboarding 3 of 3). No mockup exists for this step, so it follows S2 and S3:
/// a grouped form with the same nav bar, sections and Continue button (DESIGN.md components).
struct LocationView: View {
    @StateObject private var viewModel: LocationViewModel
    private let onFinished: () -> Void
    private let onBack: () -> Void

    @Environment(\.openURL) private var openURL

    init(
        viewModel: @autoclosure @escaping () -> LocationViewModel,
        onFinished: @escaping () -> Void,
        onBack: @escaping () -> Void
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.onFinished = onFinished
        self.onBack = onBack
    }

    var body: some View {
        NavigationStack {
            Form {
                introSection
                if viewModel.showsDistance {
                    distanceSection
                }
                actionSection
            }
            .textCase(nil)
            .disabled(viewModel.isLoading)
            .overlay {
                if viewModel.isLoading {
                    ProgressView()
                }
            }
            .navigationTitle("Location")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onBack) {
                        Label("Back", systemImage: "chevron.left")
                            .labelStyle(.titleAndIcon)
                    }
                    .disabled(viewModel.isSaving)
                }
                ToolbarItem(placement: .primaryAction) {
                    Text("3 of 3")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Step 3 of 3")
                }
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.permission)
        }
        .tint(.pulsePurple)
        .sensoryFeedback(.selection, trigger: viewModel.distanceKm)
        .onChange(of: viewModel.isFinished) { _, finished in
            if finished { onFinished() }
        }
    }

    // MARK: - Sections

    private var introSection: some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: "location.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(Color.pulsePurple)
                    .frame(width: 64, height: 64)
                    .background(Color.pulsePurple.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)

                Text("Find minds nearby")
                    .font(.title3.weight(.semibold))

                Text("Pulsechat uses your approximate location to match you with people around you.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)

            PulseFormRow(title: "Location access", systemImage: "location", value: permissionText) {
                EmptyView()
            }
        } footer: {
            Label(
                "Location is approximate. Others see \u{201C}~3 km away\u{201D}, never your exact spot.",
                systemImage: "lock.fill"
            )
        }
    }

    private var distanceSection: some View {
        Section {
            VStack(spacing: 8) {
                Slider(
                    value: $viewModel.distanceIndex,
                    in: 0...Double(viewModel.distanceOptions.count - 1),
                    step: 1
                ) {
                    Text("Show people within")
                } minimumValueLabel: {
                    Text("\(viewModel.distanceOptions.first ?? 0) km")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } maximumValueLabel: {
                    Text("\(viewModel.distanceOptions.last ?? 0) km")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityValue("\(viewModel.distanceKm) kilometres")
            }
            .padding(.vertical, 4)
        } header: {
            HStack {
                Text("Show people within")
                Spacer()
                Text(viewModel.distanceText)
                    .monospacedDigit()
                    .foregroundStyle(Color.pulsePurple)
            }
            .accessibilityElement(children: .combine)
        } footer: {
            Text("Used only for matching on Nearby. You can change it later in Settings.")
        }
    }

    @ViewBuilder
    private var actionSection: some View {
        Section {
            switch viewModel.permission {
            case .notDetermined:
                primaryButton("Allow location") { viewModel.allowLocation() }
            case .allowed:
                primaryButton("Finish setup") { viewModel.finish() }
            case .denied, .restricted:
                if viewModel.canOpenSettings {
                    primaryButton("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    }
                }
                if viewModel.canUseCampusOnly {
                    Button("Continue with My campus only") { viewModel.continueWithCampusOnly() }
                        .frame(maxWidth: .infinity)
                        .disabled(viewModel.isSaving)
                        .listRowBackground(Color.clear)
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let deniedText {
                    Text(deniedText)
                }
                if let error = viewModel.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if viewModel.isSaving {
                    ProgressView().tint(.white)
                } else {
                    Text(title)
                }
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .buttonBorderShape(.roundedRectangle(radius: 14))
        .disabled(viewModel.isSaving)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }

    // MARK: - Text

    private var permissionText: String {
        switch viewModel.permission {
        case .notDetermined: return "Not set"
        case .allowed: return "Allowed"
        case .denied: return "Off"
        case .restricted: return "Restricted"
        }
    }

    private var deniedText: String? {
        switch viewModel.permission {
        case .denied where viewModel.canUseCampusOnly:
            return "Nearby needs your location. Turn it on in Settings, or match only with verified students on My campus."
        case .denied:
            return "Nearby needs your location. Turn on location for Pulsechat in Settings, then come back."
        case .restricted:
            return viewModel.canUseCampusOnly
                ? "Location is restricted on this device. You can still match on My campus."
                : "Location is restricted on this device, so Nearby matching isn't available."
        default:
            return nil
        }
    }
}
