import SwiftUI

// MARK: - Colors

extension Color {
    /// Primary brand color used for the app icon, primary buttons and selected chips.
    static let pulsePurple = Color(hex: "#7C3AED")
    /// Darker brand shade for gradients.
    static let pulsePurpleDeep = Color(hex: "#5B21B6")
}

// MARK: - App icon

/// The rounded purple app icon with the pulse glyph, used on the splash and sign-in screens.
struct PulseAppIcon: View {
    var size: CGFloat = 96

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [.pulsePurple, .pulsePurpleDeep],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .shadow(color: Color.pulsePurple.opacity(0.35), radius: size * 0.16, y: size * 0.06)
            .accessibilityHidden(true)
    }
}

// MARK: - Buttons

/// Full-width filled button in the brand color.
struct PulsePrimaryButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 14
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 22)
            .padding(.vertical, 15)
            .background(
                Color.pulsePurple.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
    }
}

// MARK: - Segmented control

/// Capsule segmented control in the brand style, e.g. "I am", "Show me" and Nearby / My campus.
struct PulseSegmentedControl<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let title: String
        var isEnabled: Bool = true
        var id: Value { value }
    }

    let options: [Option]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { option in
                let isSelected = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .background(
                            Capsule().fill(isSelected ? Color.pulsePurple : Color.clear)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!option.isEnabled)
                .opacity(option.isEnabled ? 1 : 0.4)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color(.secondarySystemBackground), in: Capsule())
        .animation(.easeInOut(duration: 0.2), value: selection)
    }
}

// MARK: - Form rows

/// A row for grouped forms (Settings, onboarding): title, optional value, and a trailing accessory.
struct PulseFormRow<Accessory: View>: View {
    let title: String
    var systemImage: String?
    var value: String?
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(spacing: 12) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.pulsePurple)
                    .frame(width: 24)
            }

            Text(title)
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            if let value {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            accessory()
        }
        .font(.body)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

extension PulseFormRow where Accessory == EmptyView {
    init(title: String, systemImage: String? = nil, value: String? = nil) {
        self.init(title: title, systemImage: systemImage, value: value, accessory: { EmptyView() })
    }
}

/// Grouped section with an uppercase caption header and an optional footer.
struct PulseFormSection<Content: View>: View {
    let header: String
    var footer: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(header.uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )

            if let footer {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
        }
    }
}

// MARK: - Chips

/// Selectable capsule chip, used for interests and filters.
struct PulseChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(
                    isSelected ? Color.pulsePurple : Color(.secondarySystemBackground),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
