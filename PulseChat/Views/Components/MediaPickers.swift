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

/// Presents the system Photos & Videos picker (PHPickerViewController) and exports the selected media to a temporary file URL.
struct PhotosMediaPicker: UIViewControllerRepresentable {
    let onPicked: (URL, AttachmentKind) -> Void
    let onError: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.selectionLimit = 1
        config.filter = .any(of: [.images, .videos])
        config.preferredAssetRepresentationMode = .current

        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        private let parent: PhotosMediaPicker

        init(_ parent: PhotosMediaPicker) {
            self.parent = parent
        }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            parent.dismiss()
            guard let provider = results.first?.itemProvider else { return }

            if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                loadMovie(from: provider, typeIdentifier: UTType.movie.identifier)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.video.identifier) {
                loadMovie(from: provider, typeIdentifier: UTType.video.identifier)
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                loadImage(from: provider)
            } else {
                DispatchQueue.main.async {
                    self.parent.onError("Unsupported media item selected.")
                }
            }
        }

        private func loadMovie(from provider: NSItemProvider, typeIdentifier: String) {
            provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                if let error {
                    DispatchQueue.main.async {
                        self.parent.onError("Could not load video: \(error.localizedDescription)")
                    }
                    return
                }
                guard let url else { return }
                let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
                let destURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("Video-\(UUID().uuidString).\(ext)")
                do {
                    try FileManager.default.copyItem(at: url, to: destURL)
                    DispatchQueue.main.async {
                        self.parent.onPicked(destURL, .video)
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.parent.onError("Could not stage selected video: \(error.localizedDescription)")
                    }
                }
            }
        }

        private func loadImage(from provider: NSItemProvider) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
                if let data, let image = UIImage(data: data) {
                    self.saveAndEmitJPEG(image)
                    return
                }

                if provider.canLoadObject(ofClass: UIImage.self) {
                    provider.loadObject(ofClass: UIImage.self) { object, objError in
                        if let image = object as? UIImage {
                            self.saveAndEmitJPEG(image)
                        } else {
                            let message = objError?.localizedDescription ?? error?.localizedDescription ?? "Could not load photo."
                            DispatchQueue.main.async {
                                self.parent.onError(message)
                            }
                        }
                    }
                } else {
                    let message = error?.localizedDescription ?? "Could not load photo."
                    DispatchQueue.main.async {
                        self.parent.onError(message)
                    }
                }
            }
        }

        private func saveAndEmitJPEG(_ image: UIImage) {
            let destURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("Photo-\(UUID().uuidString).jpg")
            guard let jpegData = image.jpegData(compressionQuality: 0.82) else {
                DispatchQueue.main.async {
                    self.parent.onError("Could not encode selected photo.")
                }
                return
            }
            do {
                try jpegData.write(to: destURL, options: .atomic)
                DispatchQueue.main.async {
                    self.parent.onPicked(destURL, .image)
                }
            } catch {
                DispatchQueue.main.async {
                    self.parent.onError("Could not stage selected photo: \(error.localizedDescription)")
                }
            }
        }
    }
}
