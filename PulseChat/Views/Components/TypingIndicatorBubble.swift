import Combine
import SwiftUI

/// Animated 3-dot bubble displayed when one or more participants are typing.
struct TypingIndicatorBubble: View {
    let label: String
    @State private var activeDot = 0

    private let timer = Timer.publish(every: 0.35, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle()
                            .fill(Color.secondary.opacity(activeDot == index ? 0.9 : 0.35))
                            .frame(width: 7, height: 7)
                            .scaleEffect(activeDot == index ? 1.2 : 0.9)
                            .animation(.easeInOut(duration: 0.25), value: activeDot)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
            Spacer()
        }
        .onReceive(timer) { _ in
            activeDot = (activeDot + 1) % 3
        }
    }
}
