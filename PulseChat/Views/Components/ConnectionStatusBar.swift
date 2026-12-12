import SwiftUI

/// Compact pill showing live connection status; tapping toggles a simulated drop or reconnect.
struct ConnectionPillView: View {
    let state: ConnectionState
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Circle()
                    .fill(state.indicatorColor)
                    .frame(width: 8, height: 8)
                Text(state.statusText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(
                Capsule()
                    .stroke(state.indicatorColor.opacity(0.35), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Connection status: \(state.statusText)")
    }
}

/// Banner shown at the top of a chat room when offline or reconnecting.
struct ConnectionBannerView: View {
    let state: ConnectionState
    let onReconnect: () -> Void

    var body: some View {
        if !state.isConnected {
            HStack(spacing: 10) {
                Image(systemName: state == .disconnected ? "wifi.slash" : "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(state.indicatorColor)

                Text(state.statusText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)

                Spacer()

                Button("Reconnect") {
                    onReconnect()
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(state.indicatorColor.opacity(0.12))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
