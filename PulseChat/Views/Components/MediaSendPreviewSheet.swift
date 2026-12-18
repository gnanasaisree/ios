import AVKit
import SwiftUI
import UIKit

/// Represents a picked or captured photo/video awaiting user preview before sending.
struct PendingMediaAttachment: Identifiable {
    let id = UUID()
    let url: URL
    let kind: AttachmentKind
}

/// Modal preview screen shown after picking/capturing a photo or video so the user can review and add a caption before sending.
struct MediaSendPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss

    let item: PendingMediaAttachment
    @State var caption: String
    let onCancel: () -> Void
    let onSend: (String) -> Void

    @State private var player: AVPlayer?
    @State private var previewImage: UIImage?
    @State private var fileSizeText: String = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                ZStack {
                    Color.black.opacity(0.92)

                    if item.kind == .video {
                        if let player {
                            VideoPlayer(player: player)
                        } else {
                            ProgressView()
                                .tint(.white)
                        }
                    } else if let previewImage {
                        Image(uiImage: previewImage)
                            .resizable()
                            .scaledToFit()
                    } else {
                        ProgressView()
                            .tint(.white)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 12)

                if !fileSizeText.isEmpty {
                    Text(fileSizeText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    TextField("Add a caption...", text: $caption, axis: .vertical)
                        .lineLimit(1...4)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    Button {
                        player?.pause()
                        onSend(caption)
                        dismiss()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(Color.accentColor)
                    }
                    .accessibilityLabel("Send Media")
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
            .navigationTitle(item.kind == .video ? "Preview Video" : "Preview Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        player?.pause()
                        onCancel()
                        dismiss()
                    }
                }
            }
            .onAppear {
                loadPreview()
            }
            .onDisappear {
                player?.pause()
                player = nil
            }
        }
    }

    private func loadPreview() {
        if let attrs = try? FileManager.default.attributesOfItem(atPath: item.url.path),
           let size = (attrs[.size] as? NSNumber)?.int64Value {
            fileSizeText = ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }

        if item.kind == .video {
            let avPlayer = AVPlayer(url: item.url)
            self.player = avPlayer
            avPlayer.play()
        } else {
            DispatchQueue.global(qos: .userInitiated).async {
                if let data = try? Data(contentsOf: item.url),
                   let img = UIImage(data: data) {
                    DispatchQueue.main.async {
                        self.previewImage = img
                    }
                }
            }
        }
    }
}

/// Renders an inline photo or video thumbnail preview inside a chat message bubble.
struct AttachmentMediaPreviewView: View {
    let attachment: MessageAttachment
    let localMediaURL: URL?
    let isOutgoing: Bool
    let isDownloading: Bool

    @State private var thumbnail: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isOutgoing ? Color.white.opacity(0.16) : Color(.tertiarySystemBackground))
                    .frame(width: 220, height: 155)

                if let thumbnail {
                    Image(uiImage: thumbnail)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 220, height: 155)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    VStack(spacing: 8) {
                        if isDownloading || localMediaURL == nil {
                            ProgressView()
                                .tint(isOutgoing ? .white : Color.accentColor)
                        } else {
                            Image(systemName: attachment.systemImageName)
                                .font(.system(size: 28, weight: .semibold))
                                .foregroundStyle(isOutgoing ? .white : Color.accentColor)
                        }
                    }
                }

                if attachment.kind == .video {
                    Circle()
                        .fill(Color.black.opacity(0.55))
                        .frame(width: 48, height: 48)
                        .overlay(
                            Image(systemName: "play.fill")
                                .font(.system(size: 20, weight: .bold))
                                .foregroundStyle(.white)
                                .offset(x: 2)
                        )

                    if let duration = attachment.formattedDuration {
                        VStack {
                            Spacer()
                            HStack {
                                Text(duration)
                                    .font(.caption2.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Color.black.opacity(0.65), in: Capsule())
                                Spacer()
                            }
                            .padding(8)
                        }
                        .frame(width: 220, height: 155)
                    }
                }
            }

            HStack(spacing: 6) {
                Image(systemName: attachment.systemImageName)
                    .font(.caption2)
                Text(attachment.subtitleText)
                    .font(.caption2)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.caption2)
            }
            .foregroundStyle(isOutgoing ? Color.white.opacity(0.85) : .secondary)
            .frame(width: 220)
        }
        .task(id: localMediaURL) {
            await generateThumbnailIfPossible()
        }
    }

    private func generateThumbnailIfPossible() async {
        guard let url = localMediaURL else { return }
        if attachment.kind == .image {
            let loaded = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return UIImage(data: data)
            }.value
            await MainActor.run {
                self.thumbnail = loaded
            }
        } else if attachment.kind == .video {
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 480, height: 480)
            let time = CMTime(seconds: 0.1, preferredTimescale: 600)
            let cgImage = await Task.detached(priority: .userInitiated) { () -> CGImage? in
                try? generator.copyCGImage(at: time, actualTime: nil)
            }.value
            if let cgImage {
                await MainActor.run {
                    self.thumbnail = UIImage(cgImage: cgImage)
                }
            }
        }
    }
}
