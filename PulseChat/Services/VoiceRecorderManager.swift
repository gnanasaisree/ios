import AVFoundation
import Combine
import Foundation

/// Records compressed AAC (.m4a) voice notes and supports local playback preview using AVFoundation + Combine.
final class VoiceRecorderManager: NSObject, ObservableObject, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
    @Published private(set) var isRecording = false
    @Published private(set) var isPlayingPreview = false
    @Published private(set) var elapsedSeconds: TimeInterval = 0
    @Published private(set) var normalizedPower: Float = 0
    @Published private(set) var recordedFileURL: URL?
    @Published var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var player: AVAudioPlayer?
    private var meterTimerCancellable: AnyCancellable?

    deinit {
        stopPlayback()
        cancelRecording()
    }

    var formattedDuration: String {
        let total = Int(elapsedSeconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    func requestPermissionAndStartRecording() {
        errorMessage = nil
        AVAudioApplication.requestRecordPermission { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                if granted {
                    self.startRecording()
                } else {
                    self.errorMessage = "Microphone access is required to record voice notes. Enable it in Settings."
                }
            }
        }
    }

    func startRecording() {
        stopPlayback()
        removeRecordedFile()

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)

            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("VoiceNote-\(Int(Date().timeIntervalSince1970)).m4a")

            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 22050,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue
            ]

            let audioRecorder = try AVAudioRecorder(url: fileURL, settings: settings)
            audioRecorder.delegate = self
            audioRecorder.isMeteringEnabled = true
            audioRecorder.record()

            recorder = audioRecorder
            recordedFileURL = fileURL
            elapsedSeconds = 0
            normalizedPower = 0
            isRecording = true

            meterTimerCancellable = Timer.publish(every: 0.08, on: .main, in: .common)
                .autoconnect()
                .sink { [weak self] _ in
                    guard let self, let recorder = self.recorder, recorder.isRecording else { return }
                    recorder.updateMeters()
                    self.elapsedSeconds = recorder.currentTime
                    let db = recorder.averagePower(forChannel: 0)
                    let clamped = max(-50, min(db, 0))
                    self.normalizedPower = (clamped + 50) / 50
                }
        } catch {
            isRecording = false
            errorMessage = "Could not start recording: \(error.localizedDescription)"
        }
    }

    func stopRecording() {
        meterTimerCancellable?.cancel()
        meterTimerCancellable = nil
        if let recorder, recorder.isRecording {
            elapsedSeconds = recorder.currentTime
            recorder.stop()
        }
        isRecording = false
        normalizedPower = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func togglePreviewPlayback() {
        if isPlayingPreview {
            stopPlayback()
            return
        }
        guard let url = recordedFileURL else { return }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try AVAudioSession.sharedInstance().setActive(true)
            let audioPlayer = try AVAudioPlayer(contentsOf: url)
            audioPlayer.delegate = self
            audioPlayer.play()
            player = audioPlayer
            isPlayingPreview = true
        } catch {
            errorMessage = "Playback failed: \(error.localizedDescription)"
        }
    }

    func stopPlayback() {
        player?.stop()
        player = nil
        isPlayingPreview = false
    }

    func cancelRecording() {
        stopPlayback()
        stopRecording()
        removeRecordedFile()
        elapsedSeconds = 0
    }

    private func removeRecordedFile() {
        if let url = recordedFileURL {
            try? FileManager.default.removeItem(at: url)
        }
        recordedFileURL = nil
    }

    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            self.isPlayingPreview = false
        }
    }
}
