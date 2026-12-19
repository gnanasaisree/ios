import SwiftUI

/// S0: the loading screen shown while the app works out where to send the user.
struct SplashView: View {
    @StateObject private var viewModel: SplashViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ringsExpanded = false

    private let onFinish: (SplashDestination) -> Void

    init(
        viewModel: @autoclosure @escaping () -> SplashViewModel,
        onFinish: @escaping (SplashDestination) -> Void
    ) {
        _viewModel = StateObject(wrappedValue: viewModel())
        self.onFinish = onFinish
    }

    var body: some View {
        ZStack {
            Color(.systemBackground)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Spacer()

                ZStack {
                    if !reduceMotion {
                        ForEach(0..<2, id: \.self) { index in
                            Circle()
                                .stroke(Color.pulsePurple.opacity(0.35), lineWidth: 2)
                                .frame(width: 112, height: 112)
                                .scaleEffect(ringsExpanded ? 1.9 : 1)
                                .opacity(ringsExpanded ? 0 : 0.8)
                                .animation(
                                    .easeOut(duration: 1.6)
                                        .repeatForever(autoreverses: false)
                                        .delay(Double(index) * 0.8),
                                    value: ringsExpanded
                                )
                        }
                    }

                    PulseAppIcon(size: 112)
                }
                .frame(height: 220)
                .accessibilityHidden(true)

                VStack(spacing: 8) {
                    Text("Pulsechat")
                        .font(.system(size: 34, weight: .bold, design: .rounded))

                    Text("Let's meet minds, not just profiles.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .accessibilityElement(children: .combine)

                Spacer()

                statusArea
                    .frame(height: 120)
            }
            .padding(.horizontal, 32)
        }
        .onAppear {
            ringsExpanded = true
            if viewModel.destination == nil {
                viewModel.start()
            }
        }
        .onChange(of: viewModel.destination) { _, destination in
            if let destination {
                onFinish(destination)
            }
        }
    }

    @ViewBuilder
    private var statusArea: some View {
        switch viewModel.state {
        case .loading:
            ProgressView()
                .accessibilityLabel("Loading")
        case .failed(let message):
            VStack(spacing: 14) {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Button("Try again") {
                    viewModel.start()
                }
                .buttonStyle(PulsePrimaryButtonStyle())
            }
        }
    }
}
