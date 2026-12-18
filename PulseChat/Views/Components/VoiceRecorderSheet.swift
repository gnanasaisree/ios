import SwiftUI

/// Sheet for recording, previewing, and sending a voice note in a chat room.
struct VoiceRecorderSheet: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var recorder = VoiceRecorderManager()

    let onSendVoiceNote: (URL, TimeInterval) -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(Color.red.opacity(recorder.isRecording ? 0.16 : 0.08))
                        .frame(width: 140, height: 140)
                        .scaleEffect(recorder.isRecording ? 1.0 + CGFloat(recorder.normalizedPower) * 0.35 : 1.0)
                        .animation(.easeOut(duration: 0.12), value: recorder.normalizedPower)

                    Circle()
                        .fill(recorder.isRecording ? Color.red : Color.accentColor)
                        .frame(width: 84, height: 84)
                        .overlay(
                            Image(systemName: recorder.isRecording ? "waveform" : "mic.fill")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(.white)
                        )
                }

                VStack(spacing: 6) {
                    Text(recorder.formattedDuration)
                        .font(.system(size: 36, weight: .semibold, design: .rounded).monospacedDigit())

                    Text(statusPrompt)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if let error = recorder.errorMessage {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }

                HStack(spacing: 20) {
                    if recorder.isRecording {
                        Button {
                            recorder.stopRecording()
                        } label: {
                            Label("Stop", systemImage: "stop.fill")
                                .font(.headline)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                    } else if recorder.recordedFileURL != nil {
                        Button {
                            recorder.togglePreviewPlayback()
                        } label: {
                            Label(
                                recorder.isPlayingPreview ? "Pause" : "Listen",
                                systemImage: recorder.isPlayingPreview ? "pause.fill" : "play.fill"
                            )
                            .font(.headline)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)

                        Button {
                            recorder.requestPermissionAndStartRecording()
                        } label: {
                            Label("Re-record", systemImage: "arrow.counterclockwise")
                                .font(.headline)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Button {
                            recorder.requestPermissionAndStartRecording()
                        } label: {
                            Label("Start Recording", systemImage: "mic.fill")
                                .font(.headline)
                                .padding(.horizontal, 24)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                Spacer()

                if !recorder.isRecording, let url = recorder.recordedFileURL, recorder.elapsedSeconds >= 0.3 {
                    Button {
                        let duration = recorder.elapsedSeconds
                        recorder.stopPlayback()
                        onSendVoiceNote(url, duration)
                        dismiss()
                    } label: {
                        Label("Send Voice Note", systemImage: "arrow.up.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal, 24)
                }
            }
            .padding(.bottom, 24)
            .navigationTitle("Voice Recorder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        recorder.cancelRecording()
                        dismiss()
                    }
                }
            }
            .onAppear {
                recorder.requestPermissionAndStartRecording()
            }
            .onDisappear {
                recorder.stopPlayback()
                if recorder.isRecording {
                    recorder.stopRecording()
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var statusPrompt: String {
        if recorder.isRecording {
            return "Recording audio..."
        }
        if recorder.recordedFileURL != nil {
            return recorder.isPlayingPreview ? "Playing preview..." : "Ready to send"
        }
        return "Tap Start Recording to begin"
    }
}
