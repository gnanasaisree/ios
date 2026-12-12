import SwiftUI

/// Circular avatar showing user/room initials and an optional online status dot.
struct AvatarView: View {
    let initials: String
    let color: Color
    var size: CGFloat = 46
    var showOnlineBadge: Bool = false
    var isOnline: Bool = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Circle()
                .fill(color.gradient)
                .frame(width: size, height: size)
                .overlay(
                    Text(initials)
                        .font(.system(size: size * 0.36, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                )

            if showOnlineBadge {
                Circle()
                    .fill(isOnline ? Color.green : Color.gray.opacity(0.6))
                    .frame(width: size * 0.28, height: size * 0.28)
                    .overlay(
                        Circle()
                            .stroke(Color(.systemBackground), lineWidth: 2)
                    )
            }
        }
    }
}
