import SwiftUI

/// S4 "Match" (DESCRIPTION.md screen 4, DESIGN.md §7.9 and §7.13): large title, Nearby / My campus,
/// the radar with Start, the online count within the user's distance, and the "You show up as" card.
struct MatchView: View {
    @StateObject private var viewModel: MatchViewModel
    @Environment(\.scenePhase) private var scenePhase

    init(viewModel: @autoclosure @escaping () -> MatchViewModel) {
        _viewModel = StateObject(wrappedValue: viewModel())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    modePicker
                    RadarView { viewModel.start() }
                        .padding(.vertical, 8)
                    onlineCount
                    if let profile = viewModel.profile {
                        showUpCard(profile)
                    }
                    if let error = viewModel.errorMessage {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .navigationTitle("Match")
            .overlay {
                if viewModel.isLoading {
                    ProgressView()
                }
            }
        }
        .tint(.pulsePurple)
        .sensoryFeedback(.impact, trigger: viewModel.isShowingStartNotice) { _, showing in showing }
        .alert("Matching is coming next", isPresented: $viewModel.isShowingStartNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Searching for a match is the next screen to be built.")
        }
        .onAppear { viewModel.appear() }
        .onDisappear { viewModel.disappear() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                viewModel.appear()
            } else {
                viewModel.disappear()
            }
        }
    }

    // MARK: - Parts

    private var modePicker: some View {
        VStack(spacing: 8) {
            PulseSegmentedControl(
                options: [
                    .init(value: MatchMode.nearby, title: MatchMode.nearby.title),
                    .init(value: MatchMode.campus, title: MatchMode.campus.title, isEnabled: viewModel.isCampusAvailable)
                ],
                selection: $viewModel.mode
            )
            if let hint = viewModel.campusHint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.top, 8)
    }

    private var onlineCount: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                if viewModel.showsOnlineDot {
                    Circle()
                        .fill(Color.pulseOnline)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                }
                Text(viewModel.onlineText)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            if viewModel.profile?.geohash != nil {
                Text("Within \(viewModel.distanceKm) km")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .animation(.default, value: viewModel.onlineState)
        .accessibilityElement(children: .combine)
    }

    /// DESIGN.md §7.9 icebreaker card, as the "You show up as" preview.
    private func showUpCard(_ profile: MatchProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text("You show up as")
                    .foregroundStyle(.secondary)
                Text(profile.username)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.pulsePurple)
            }
            .font(.subheadline)

            if let icebreaker = profile.icebreaker {
                VStack(alignment: .leading, spacing: 2) {
                    if let prompt = viewModel.icebreakerPrompt {
                        Text(prompt)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("\u{201C}\(icebreaker.answer)\u{201D}")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.pulseViolet50, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
