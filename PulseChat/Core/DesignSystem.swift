import SwiftUI

// MARK: - Colors

extension Color {
    /// Primary brand color used for the app icon, primary buttons and selected chips.
    static let pulsePurple = Color(hex: "#7C3AED")
    /// Darker brand shade for gradients.
    static let pulsePurpleDeep = Color(hex: "#5B21B6")

    /// DESIGN.md §2 tokens, with the proposed dark-mode values from §2.5.
    /// Radar pulse rings, orbit dots.
    static let pulseViolet500 = Color(light: "#8B5CF6", dark: "#A78BFA")
    /// Avatar background, radar middle disc.
    static let pulseViolet100 = Color(light: "#EDE9FE", dark: "#2E1D6B")
    /// Icebreaker and context cards, radar outer disc.
    static let pulseViolet50 = Color(light: "#F5F3FF", dark: "#1D1246")
    /// Online dot, "minds online" dot.
    static let pulseOnline = Color(light: "#10B981", dark: "#34D399")
    /// "Verified" text.
    static let pulseSuccessText = Color(light: "#047857", dark: "#6EE7B7")

    /// A color that follows light and dark mode.
    init(light: String, dark: String) {
        let lightColor = UIColor(Color(hex: light))
        let darkColor = UIColor(Color(hex: dark))
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor })
    }
}

// MARK: - Radar (Match hero)

/// DESIGN.md §7.13: two discs, a round Start button and pulse rings (scale 0.4 → 1.4, fading out,
/// 2.4 s, three rings 0.8 s apart). With Reduce Motion on, the rings are replaced by one still ring.
struct RadarView: View {
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if reduceMotion {
                Circle()
                    .strokeBorder(Color.pulseViolet500.opacity(0.4), lineWidth: 2)
                    .frame(width: 256, height: 256)
            } else {
                TimelineView(.animation) { context in
                    let time = context.date.timeIntervalSinceReferenceDate
                    ZStack {
                        ForEach(0..<3, id: \.self) { ring in
                            let progress = ((time + Double(ring) * 0.8).truncatingRemainder(dividingBy: 2.4)) / 2.4
                            let eased = 1 - pow(1 - progress, 2)
                            Circle()
                                .stroke(Color.pulseViolet500, lineWidth: 2)
                                .frame(width: 256, height: 256)
                                .scaleEffect(0.4 + eased)
                                .opacity(0.9 * (1 - progress))
                        }
                    }
                }
                .frame(width: 256, height: 256)
            }

            Circle()
                .fill(Color.pulseViolet50)
                .frame(width: 228, height: 228)
            Circle()
                .fill(Color.pulseViolet100)
                .frame(width: 162, height: 162)

            Button(action: action) {
                VStack(spacing: 4) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 30, weight: .semibold))
                    Text("Start")
                        .font(.subheadline.weight(.medium))
                }
                .foregroundStyle(.white)
                .frame(width: 112, height: 112)
                .background(Color.pulsePurple, in: Circle())
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start matching")
        }
        .frame(width: 300, height: 300)
    }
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

/// Interest chip (DESIGN.md §7.2). Off: clear fill, 1 pt separator border, primary text.
/// On: accent fill, white text. Display-only chips ("You both like") pass `isSelected: true`.
struct PulseChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(minHeight: 36)
                .foregroundStyle(isSelected ? Color.white : Color.primary)
                .background(isSelected ? Color.pulsePurple : Color.clear, in: Capsule())
                .overlay {
                    if !isSelected {
                        Capsule().strokeBorder(Color(.separator), lineWidth: 1)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Lays out views left to right, wrapping onto new lines, like words in a paragraph.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for subviews: Subviews, width maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if extra > maxWidth, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
