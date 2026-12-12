import Foundation
import SwiftUI

/// Represents a chat participant or the signed-in user.
struct User: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var displayName: String
    var avatarColorHex: String
    var isOnline: Bool

    init(
        id: String = UUID().uuidString,
        displayName: String,
        avatarColorHex: String = "#4F46E5",
        isOnline: Bool = true
    ) {
        self.id = id
        self.displayName = displayName
        self.avatarColorHex = avatarColorHex
        self.isOnline = isOnline
    }

    var initials: String {
        let parts = displayName
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first.map(String.init) }
        let joined = parts.joined().uppercased()
        return joined.isEmpty ? "?" : joined
    }

    var avatarColor: Color {
        Color(hex: avatarColorHex)
    }

    static let paletteHexes: [String] = [
        "#4F46E5", // Indigo
        "#0EA5E9", // Sky
        "#10B981", // Emerald
        "#F59E0B", // Amber
        "#EC4899", // Pink
        "#8B5CF6"  // Violet
    ]
}

/// Lifecycle state of an outgoing message.
enum MessageStatus: String, Codable, Equatable {
    case sending
    case sent
    case delivered
    case read
    case failed

    var label: String {
        switch self {
        case .sending: return "Sending"
        case .sent: return "Sent"
        case .delivered: return "Delivered"
        case .read: return "Read"
        case .failed: return "Failed"
        }
    }
}

/// A single chat message inside a conversation.
struct Message: Identifiable, Codable, Equatable {
    let id: String
    let conversationID: String
    let senderID: String
    let senderName: String
    let text: String
    let timestamp: Date
    var status: MessageStatus

    init(
        id: String = UUID().uuidString,
        conversationID: String,
        senderID: String,
        senderName: String,
        text: String,
        timestamp: Date = Date(),
        status: MessageStatus = .sending
    ) {
        self.id = id
        self.conversationID = conversationID
        self.senderID = senderID
        self.senderName = senderName
        self.text = text
        self.timestamp = timestamp
        self.status = status
    }
}

/// Real-time transport connection state.
enum ConnectionState: Equatable {
    case disconnected
    case connecting(attempt: Int)
    case connected
    case reconnecting(attempt: Int, delaySeconds: Int)

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    var statusText: String {
        switch self {
        case .disconnected:
            return "Offline"
        case .connecting(let attempt):
            return attempt > 1 ? "Connecting (try \(attempt))..." : "Connecting..."
        case .connected:
            return "Connected"
        case .reconnecting(let attempt, let delay):
            return "Reconnecting (#\(attempt)) in \(delay)s..."
        }
    }

    var indicatorColor: Color {
        switch self {
        case .connected: return .green
        case .connecting, .reconnecting: return .orange
        case .disconnected: return .red
        }
    }
}

/// A conversation thread (DM or group room).
struct Conversation: Identifiable, Equatable, Hashable {
    let id: String
    var title: String
    var participants: [User]
    var avatarColorHex: String
    var unreadCount: Int
    var lastMessage: Message?
    var typingUsers: [User]
    var isGroup: Bool

    init(
        id: String = UUID().uuidString,
        title: String,
        participants: [User],
        avatarColorHex: String = "#0EA5E9",
        unreadCount: Int = 0,
        lastMessage: Message? = nil,
        typingUsers: [User] = [],
        isGroup: Bool = false
    ) {
        self.id = id
        self.title = title
        self.participants = participants
        self.avatarColorHex = avatarColorHex
        self.unreadCount = unreadCount
        self.lastMessage = lastMessage
        self.typingUsers = typingUsers
        self.isGroup = isGroup
    }

    var initials: String {
        let parts = title
            .split(separator: " ")
            .prefix(2)
            .compactMap { $0.first.map(String.init) }
        let joined = parts.joined().uppercased()
        return joined.isEmpty ? "#" : joined
    }

    var avatarColor: Color {
        Color(hex: avatarColorHex)
    }

    var hasOnlineParticipant: Bool {
        participants.contains { $0.isOnline }
    }

    var typingSummary: String? {
        guard !typingUsers.isEmpty else { return nil }
        if typingUsers.count == 1 {
            return "\(typingUsers[0].displayName) is typing..."
        } else if typingUsers.count == 2 {
            return "\(typingUsers[0].displayName) and \(typingUsers[1].displayName) are typing..."
        } else {
            return "\(typingUsers.count) people are typing..."
        }
    }

    static func == (lhs: Conversation, rhs: Conversation) -> Bool {
        lhs.id == rhs.id &&
        lhs.title == rhs.title &&
        lhs.participants == rhs.participants &&
        lhs.avatarColorHex == rhs.avatarColorHex &&
        lhs.unreadCount == rhs.unreadCount &&
        lhs.lastMessage == rhs.lastMessage &&
        lhs.typingUsers == rhs.typingUsers &&
        lhs.isGroup == rhs.isGroup
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Errors emitted by the real-time chat transport.
enum ChatError: LocalizedError, Equatable {
    case notConnected
    case emptyMessage
    case conversationNotFound
    case authenticationFailed(String)
    case backendError(String)

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return "You are currently offline. Message saved as failed — tap retry once reconnected."
        case .emptyMessage:
            return "Cannot send an empty message."
        case .conversationNotFound:
            return "Conversation could not be found."
        case .authenticationFailed(let details):
            return "Authentication failed: \(details)"
        case .backendError(let details):
            return "Sync error: \(details)"
        }
    }
}

extension Color {
    /// Creates a SwiftUI Color from a 6-digit hex string like "#4F46E5".
    init(hex: String) {
        let sanitized = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: sanitized).scanHexInt64(&value)
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}
