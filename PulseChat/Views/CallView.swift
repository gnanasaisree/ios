import AVFoundation
import Combine
import SwiftUI

/// Full-screen audio & video call interface synced with Firestore call signaling.
struct CallView: View {
    let call: CallSession
    let currentUserID: String
    let onAnswer: () -> Void
    let onDecline: () -> Void
    let onEnd: () -> Void

    @State private var isMuted = false
    @State private var isSpeakerOn = true
    @State private var isCameraEnabled = true
    @State private var useFrontCamera = true
    @State private var elapsedSeconds: Int = 0
    @State private var pulseScale: CGFloat = 1.0

    private let timer = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    private var isIncomingRinging: Bool {
        call.isIncoming(for: currentUserID)
    }

    private var displayTitle: String {
        call.callerID == currentUserID ? call.conversationTitle : call.callerName
    }

    private var displayInitials: String {
        User(displayName: displayTitle).initials
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "#1E1B4B"), Color(hex: "#312E81"), Color(hex: "#0F172A")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            if call.type == .video && isCameraEnabled {
                LocalCameraPreviewView(useFrontCamera: useFrontCamera)
                    .opacity(call.status == .active ? 0.38 : 0.22)
                    .ignoresSafeArea()
            }

            VStack(spacing: 24) {
                Spacer()

                ZStack {
                    if call.status == .ringing {
                        Circle()
                            .stroke(Color.white.opacity(0.22), lineWidth: 2)
                            .frame(width: 164, height: 164)
                            .scaleEffect(pulseScale)
                            .opacity(2.0 - pulseScale)
                    }

                    AvatarView(
                        initials: displayInitials,
                        color: Color(hex: "#4F46E5"),
                        size: 112
                    )
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
                }
                .onAppear {
                    withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) {
                        pulseScale = 1.45
                    }
                }

                VStack(spacing: 8) {
                    Label(call.type.title, systemImage: call.type.systemImageName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.12), in: Capsule())

                    Text(displayTitle)
                        .font(.largeTitle.bold())
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)

                    Text(statusSubtitle)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.82))
                }

                if call.type == .video && call.status == .active {
                    HStack {
                        Spacer()
                        ZStack {
                            if isCameraEnabled {
                                LocalCameraPreviewView(useFrontCamera: useFrontCamera)
                            } else {
                                Color.black.opacity(0.65)
                                Image(systemName: "video.slash.fill")
                                    .font(.title2)
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                        }
                        .frame(width: 112, height: 154)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(Color.white.opacity(0.25), lineWidth: 1)
                        )
                        .padding(.trailing, 20)
                    }
                }

                Spacer()

                if isIncomingRinging {
                    incomingControls
                } else {
                    activeControls
                }
            }
            .padding(.bottom, 36)
        }
        .onReceive(timer) { _ in
            if call.status == .active {
                let anchor = call.answeredAt ?? call.startedAt
                elapsedSeconds = max(0, Int(Date().timeIntervalSince(anchor)))
            }
        }
        .onAppear {
            configureAudioSession(speaker: call.type == .video || isSpeakerOn)
        }
    }

    private var statusSubtitle: String {
        switch call.status {
        case .ringing:
            return isIncomingRinging ? "Incoming \(call.type.title.lowercased())..." : "Calling..."
        case .active:
            return String(format: "%02d:%02d", elapsedSeconds / 60, elapsedSeconds % 60)
        case .ended:
            return "Call Ended"
        case .declined:
            return "Call Declined"
        case .missed:
            return "Missed Call"
        }
    }

    private var incomingControls: some View {
        HStack(spacing: 56) {
            VStack(spacing: 8) {
                Button(action: onDecline) {
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(Color.red, in: Circle())
                }
                Text("Decline")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
            }

            VStack(spacing: 8) {
                Button(action: onAnswer) {
                    Image(systemName: call.type == .video ? "video.fill" : "phone.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 68, height: 68)
                        .background(Color.green, in: Circle())
                }
                Text("Accept")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    private var activeControls: some View {
        VStack(spacing: 24) {
            HStack(spacing: 28) {
                controlButton(
                    icon: isMuted ? "mic.slash.fill" : "mic.fill",
                    label: isMuted ? "Unmute" : "Mute",
                    isActive: isMuted
                ) {
                    isMuted.toggle()
                }

                controlButton(
                    icon: isSpeakerOn ? "speaker.wave.3.fill" : "speaker.fill",
                    label: "Speaker",
                    isActive: isSpeakerOn
                ) {
                    isSpeakerOn.toggle()
                    configureAudioSession(speaker: isSpeakerOn)
                }

                if call.type == .video {
                    controlButton(
                        icon: isCameraEnabled ? "video.fill" : "video.slash.fill",
                        label: isCameraEnabled ? "Camera On" : "Camera Off",
                        isActive: !isCameraEnabled
                    ) {
                        isCameraEnabled.toggle()
                    }

                    controlButton(
                        icon: "camera.rotate.fill",
                        label: "Flip",
                        isActive: false
                    ) {
                        useFrontCamera.toggle()
                    }
                }
            }

            Button(action: onEnd) {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(Color.red, in: Circle())
                    .shadow(color: .red.opacity(0.4), radius: 12, y: 4)
            }
            .accessibilityLabel("End Call")
        }
    }

    private func controlButton(
        icon: String,
        label: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isActive ? .black : .white)
                    .frame(width: 54, height: 54)
                    .background(isActive ? Color.white : Color.white.opacity(0.18), in: Circle())

                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .buttonStyle(.plain)
    }

    private func configureAudioSession(speaker: Bool) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: speaker ? [.defaultToSpeaker] : [])
        try? session.setActive(true)
    }
}

/// Shows live device camera feed when hardware is available, with a graceful Simulator fallback.
private struct LocalCameraPreviewView: UIViewRepresentable {
    let useFrontCamera: Bool

    func makeUIView(context: Context) -> CameraPreviewContainer {
        let view = CameraPreviewContainer()
        view.configureSession(useFront: useFrontCamera)
        return view
    }

    func updateUIView(_ uiView: CameraPreviewContainer, context: Context) {
        uiView.configureSession(useFront: useFrontCamera)
    }

    final class CameraPreviewContainer: UIView {
        private var session: AVCaptureSession?
        private var previewLayer: AVCaptureVideoPreviewLayer?
        private var currentFront: Bool?

        override func layoutSubviews() {
            super.layoutSubviews()
            previewLayer?.frame = bounds
        }

        func configureSession(useFront: Bool) {
            guard currentFront != useFront else { return }
            currentFront = useFront

            let position: AVCaptureDevice.Position = useFront ? .front : .back
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                backgroundColor = UIColor.black.withAlphaComponent(0.35)
                return
            }

            if session == nil {
                let captureSession = AVCaptureSession()
                captureSession.sessionPreset = .medium
                let layer = AVCaptureVideoPreviewLayer(session: captureSession)
                layer.videoGravity = .resizeAspectFill
                layer.frame = bounds
                self.layer.addSublayer(layer)
                self.previewLayer = layer
                self.session = captureSession
            }

            guard let captureSession = session else { return }
            captureSession.beginConfiguration()
            captureSession.inputs.forEach { captureSession.removeInput($0) }
            if captureSession.canAddInput(input) {
                captureSession.addInput(input)
            }
            captureSession.commitConfiguration()

            if !captureSession.isRunning {
                DispatchQueue.global(qos: .userInitiated).async {
                    captureSession.startRunning()
                }
            }
        }

        deinit {
            session?.stopRunning()
        }
    }
}
