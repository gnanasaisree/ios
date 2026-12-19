import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Captures a photo or video using the device camera and writes it to a temporary file URL.
struct CameraCapturePicker: UIViewControllerRepresentable {
    let onPicked: (URL, AttachmentKind) -> Void
    let onError: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    static var isCameraAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        picker.videoQuality = .typeMedium
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraCapturePicker

        init(_ parent: CameraCapturePicker) {
            self.parent = parent
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            defer { parent.dismiss() }

            if let videoURL = info[.mediaURL] as? URL {
                let destURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("CameraVideo-\(UUID().uuidString).mov")
                do {
                    if FileManager.default.fileExists(atPath: destURL.path) {
                        try FileManager.default.removeItem(at: destURL)
                    }
                    try FileManager.default.copyItem(at: videoURL, to: destURL)
                    parent.onPicked(destURL, .video)
                } catch {
                    parent.onError("Could not read captured video: \(error.localizedDescription)")
                }
                return
            }

            if let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage {
                let destURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("CameraPhoto-\(UUID().uuidString).jpg")
                guard let jpegData = image.jpegData(compressionQuality: 0.82) else {
                    parent.onError("Could not encode captured photo.")
                    return
                }
                do {
                    try jpegData.write(to: destURL, options: .atomic)
                    parent.onPicked(destURL, .image)
                } catch {
                    parent.onError("Could not save captured photo: \(error.localizedDescription)")
                }
            }
        }
    }
}

/// Exports a photo or video chosen with SwiftUI's `PhotosPicker` to a temporary file URL.
enum PhotosPickerLoader {
    static let filter: PHPickerFilter = .any(of: [.images, .videos])

    static func load(_ item: PhotosPickerItem) async throws -> (URL, AttachmentKind) {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else {
                throw ChatError.fileReadFailed("Could not load video.")
            }
            return (movie.url, .video)
        }

        guard let data = try await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else {
            throw ChatError.fileReadFailed("Could not load photo.")
        }
        guard let jpegData = image.jpegData(compressionQuality: 0.82) else {
            throw ChatError.fileReadFailed("Could not encode selected photo.")
        }
        let destURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("Photo-\(UUID().uuidString).jpg")
        try jpegData.write(to: destURL, options: .atomic)
        return (destURL, .image)
    }
}

/// Copies a picked movie out of the picker's short-lived sandbox into the app's temporary directory.
private struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let destURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("Video-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: destURL)
            return PickedMovie(url: destURL)
        }
    }
}
