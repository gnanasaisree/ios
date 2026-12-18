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

/// Distinguishes files, folders, photos, videos, and voice notes.
enum AttachmentKind: String, Codable, Equatable {
    case file
    case folder
    case image
    case video
    case audio
}

/// Metadata for an attachment (file, zipped folder, photo, video, or voice note) stored in Cloud Firestore.
struct MessageAttachment: Codable, Equatable, Hashable {
    let name: String
    let kind: AttachmentKind
    let sizeBytes: Int64
    let itemCount: Int?
    let chunkCount: Int
    let mimeType: String
    let storagePath: String
    let durationSeconds: TimeInterval?

    init(
        name: String,
        kind: AttachmentKind,
        sizeBytes: Int64,
        itemCount: Int? = nil,
        chunkCount: Int,
        mimeType: String,
        storagePath: String,
        durationSeconds: TimeInterval? = nil
    ) {
        self.name = name
        self.kind = kind
        self.sizeBytes = sizeBytes
        self.itemCount = itemCount
        self.chunkCount = chunkCount
        self.mimeType = mimeType
        self.storagePath = storagePath
        self.durationSeconds = durationSeconds
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }

    var formattedDuration: String? {
        guard let durationSeconds, durationSeconds > 0 else { return nil }
        let total = Int(durationSeconds.rounded())
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    var subtitleText: String {
        switch kind {
        case .folder:
            if let itemCount {
                let itemLabel = itemCount == 1 ? "1 item" : "\(itemCount) items"
                return "Folder • \(itemLabel) • \(formattedSize)"
            }
            return "Folder • \(formattedSize)"
        case .audio:
            if let duration = formattedDuration {
                return "Voice Note • \(duration) • \(formattedSize)"
            }
            return "Voice Note • \(formattedSize)"
        case .video:
            if let duration = formattedDuration {
                return "Video • \(duration) • \(formattedSize)"
            }
            return "Video • \(formattedSize)"
        case .image:
            return "Photo • \(formattedSize)"
        case .file:
            return formattedSize
        }
    }

    var systemImageName: String {
        switch kind {
        case .folder:
            return "folder.fill"
        case .image:
            return "photo.fill"
        case .video:
            return "video.fill"
        case .audio:
            return "waveform"
        case .file:
            let lower = name.lowercased()
            if lower.hasSuffix(".pdf") { return "doc.richtext.fill" }
            if [".png", ".jpg", ".jpeg", ".heic", ".gif", ".webp"].contains(where: { lower.hasSuffix($0) }) {
                return "photo.fill"
            }
            if [".mp4", ".mov", ".m4v"].contains(where: { lower.hasSuffix($0) }) {
                return "video.fill"
            }
            if [".m4a", ".mp3", ".wav", ".aac"].contains(where: { lower.hasSuffix($0) }) {
                return "waveform"
            }
            if [".zip", ".tar", ".gz"].contains(where: { lower.hasSuffix($0) }) {
                return "doc.zipper"
            }
            if [".swift", ".py", ".js", ".ts", ".json", ".md", ".txt"].contains(where: { lower.hasSuffix($0) }) {
                return "doc.text.fill"
            }
            return "doc.fill"
        }
    }

    var defaultCaptionPrefix: String {
        switch kind {
        case .folder: return "📁"
        case .image: return "📷"
        case .video: return "🎬"
        case .audio: return "🎤"
        case .file: return "📎"
        }
    }
}

/// Call media type.
enum CallType: String, Codable, Equatable {
    case audio
    case video

    var title: String {
        switch self {
        case .audio: return "Voice Call"
        case .video: return "Video Call"
        }
    }

    var systemImageName: String {
        switch self {
        case .audio: return "phone.fill"
        case .video: return "video.fill"
        }
    }
}

/// Real-time call signaling lifecycle.
enum CallStatus: String, Codable, Equatable {
    case ringing
    case active
    case ended
    case declined
    case missed
}

/// Represents a real-time audio or video call session synced via Cloud Firestore.
struct CallSession: Identifiable, Equatable {
    let id: String
    let conversationID: String
    let conversationTitle: String
    let callerID: String
    let callerName: String
    let participantIDs: [String]
    let type: CallType
    var status: CallStatus
    let startedAt: Date
    var answeredAt: Date?

    func isIncoming(for userID: String) -> Bool {
        callerID != userID && status == .ringing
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
    let attachment: MessageAttachment?

    init(
        id: String = UUID().uuidString,
        conversationID: String,
        senderID: String,
        senderName: String,
        text: String,
        timestamp: Date = Date(),
        status: MessageStatus = .sending,
        attachment: MessageAttachment? = nil
    ) {
        self.id = id
        self.conversationID = conversationID
        self.senderID = senderID
        self.senderName = senderName
        self.text = text
        self.timestamp = timestamp
        self.status = status
        self.attachment = attachment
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
    case fileReadFailed(String)
    case uploadFailed(String)
    case permissionDenied(String)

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
        case .fileReadFailed(let details):
            return "Could not read selected item: \(details)"
        case .uploadFailed(let details):
            return "Upload failed: \(details)"
        case .permissionDenied(let details):
            return "Permission required: \(details)"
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
