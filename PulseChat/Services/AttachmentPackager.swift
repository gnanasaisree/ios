import AVFoundation
import Foundation
import UniformTypeIdentifiers

/// Prepares user-picked files, folders (zipped), photos, videos, and voice notes for upload.
struct PreparedAttachment {
    let localFileURL: URL
    let name: String
    let kind: AttachmentKind
    let sizeBytes: Int64
    let itemCount: Int?
    let mimeType: String
    let durationSeconds: TimeInterval?
}

enum AttachmentPackager {
    static let maxUploadBytes: Int64 = 10 * 1024 * 1024 // 10 MB (Spark Firestore chunked limit)

    static func prepare(
        from sourceURL: URL,
        kindOverride: AttachmentKind? = nil,
        durationSeconds: TimeInterval? = nil
    ) throws -> PreparedAttachment {
        let didStartAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        var isDirObjC: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: sourceURL.path, isDirectory: &isDirObjC)
        let isDirectory: Bool
        if exists {
            isDirectory = isDirObjC.boolValue
        } else {
            isDirectory = (try? sourceURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        }

        let stagingDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PulseChatUploads", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        if isDirectory {
            return try prepareFolder(at: sourceURL, stagingDir: stagingDir)
        } else {
            let contentType = UTType(filenameExtension: sourceURL.pathExtension)
            return try prepareFile(
                at: sourceURL,
                contentType: contentType,
                stagingDir: stagingDir,
                kindOverride: kindOverride,
                durationSeconds: durationSeconds
            )
        }
    }

    private static func prepareFile(
        at sourceURL: URL,
        contentType: UTType?,
        stagingDir: URL,
        kindOverride: AttachmentKind?,
        durationSeconds: TimeInterval?
    ) throws -> PreparedAttachment {
        var coordinationError: NSError?
        var copyError: Error?
        let fileName = sourceURL.lastPathComponent
        let destinationURL = stagingDir.appendingPathComponent(fileName)

        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: sourceURL, options: [], error: &coordinationError) { coordinatedURL in
            do {
                try FileManager.default.copyItem(at: coordinatedURL, to: destinationURL)
            } catch {
                copyError = error
            }
        }

        if coordinationError != nil {
            do {
                if FileManager.default.fileExists(atPath: destinationURL.path) {
                    try FileManager.default.removeItem(at: destinationURL)
                }
                try FileManager.default.copyItem(at: sourceURL, to: destinationURL)
            } catch {
                throw ChatError.fileReadFailed(error.localizedDescription)
            }
        } else if let copyError {
            throw ChatError.fileReadFailed(copyError.localizedDescription)
        }

        let attributes = try FileManager.default.attributesOfItem(atPath: destinationURL.path)
        let sizeBytes = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        guard sizeBytes <= maxUploadBytes else {
            try? FileManager.default.removeItem(at: stagingDir)
            throw ChatError.uploadFailed("Item exceeds the 10 MB upload limit.")
        }

        let resolvedType = contentType ?? UTType(filenameExtension: sourceURL.pathExtension)
        let mimeType = resolvedType?.preferredMIMEType ?? "application/octet-stream"
        let detectedKind = kindOverride ?? inferKind(from: resolvedType, fileExtension: sourceURL.pathExtension)

        let resolvedDuration: TimeInterval?
        if let durationSeconds {
            resolvedDuration = durationSeconds
        } else if detectedKind == .audio || detectedKind == .video {
            resolvedDuration = mediaDurationSeconds(for: destinationURL)
        } else {
            resolvedDuration = nil
        }

        return PreparedAttachment(
            localFileURL: destinationURL,
            name: fileName,
            kind: detectedKind,
            sizeBytes: sizeBytes,
            itemCount: nil,
            mimeType: mimeType,
            durationSeconds: resolvedDuration
        )
    }

    private static func inferKind(from contentType: UTType?, fileExtension: String) -> AttachmentKind {
        if let contentType {
            if contentType.conforms(to: .image) { return .image }
            if contentType.conforms(to: .movie) || contentType.conforms(to: .video) { return .video }
            if contentType.conforms(to: .audio) { return .audio }
        }
        let ext = fileExtension.lowercased()
        if ["png", "jpg", "jpeg", "heic", "gif", "webp"].contains(ext) { return .image }
        if ["mov", "mp4", "m4v"].contains(ext) { return .video }
        if ["m4a", "mp3", "wav", "aac"].contains(ext) { return .audio }
        return .file
    }

    private static func mediaDurationSeconds(for url: URL) -> TimeInterval? {
        let asset = AVURLAsset(url: url)
        let seconds = CMTimeGetSeconds(asset.duration)
        guard seconds.isFinite && seconds > 0 else { return nil }
        return seconds
    }

    private static func prepareFolder(at folderURL: URL, stagingDir: URL) throws -> PreparedAttachment {
        let itemCount = countFiles(in: folderURL)
        let zipName = "\(folderURL.lastPathComponent).zip"
        let destinationURL = stagingDir.appendingPathComponent(zipName)

        var coordinationError: NSError?
        var copyError: Error?

        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: folderURL, options: .forUploading, error: &coordinationError) { zipURL in
            do {
                try FileManager.default.copyItem(at: zipURL, to: destinationURL)
            } catch {
                copyError = error
            }
        }

        if coordinationError != nil || copyError != nil {
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try? FileManager.default.removeItem(at: destinationURL)
            }
            try PureSwiftZipArchive.zipDirectory(at: folderURL, to: destinationURL)
        }

        let attributes = try FileManager.default.attributesOfItem(atPath: destinationURL.path)
        let sizeBytes = (attributes[.size] as? NSNumber)?.int64Value ?? 0
        guard sizeBytes <= maxUploadBytes else {
            try? FileManager.default.removeItem(at: stagingDir)
            throw ChatError.uploadFailed("Zipped folder exceeds the 10 MB upload limit.")
        }

        return PreparedAttachment(
            localFileURL: destinationURL,
            name: zipName,
            kind: .folder,
            sizeBytes: sizeBytes,
            itemCount: itemCount,
            mimeType: "application/zip",
            durationSeconds: nil
        )
    }

    private static func countFiles(in folderURL: URL) -> Int {
        guard let enumerator = FileManager.default.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        var count = 0
        for case let fileURL as URL in enumerator {
            if let isFile = try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile, isFile {
                count += 1
            }
        }
        return count
    }
}

/// Minimal Store-mode PKZIP writer used as a fallback when NSFileCoordinator(.forUploading) is unavailable.
private enum PureSwiftZipArchive {
    private struct CentralEntry {
        let nameData: Data
        let crc32: UInt32
        let size: UInt32
        let localHeaderOffset: UInt32
    }

    static func zipDirectory(at directoryURL: URL, to destinationURL: URL) throws {
        let rootName = directoryURL.lastPathComponent
        let basePath = directoryURL.standardizedFileURL.path
        var archive = Data()
        var centralEntries: [CentralEntry] = []

        if let enumerator = FileManager.default.enumerator(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let fileURL as URL in enumerator {
                let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
                guard values?.isRegularFile == true else { continue }

                let filePath = fileURL.standardizedFileURL.path
                let relative = filePath.hasPrefix(basePath)
                    ? String(filePath.dropFirst(basePath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    : fileURL.lastPathComponent
                let entryPath = "\(rootName)/\(relative)"
                guard let nameData = entryPath.data(using: .utf8) else { continue }

                let fileData = try Data(contentsOf: fileURL)
                let size = UInt32(fileData.count)
                let crc = crc32(of: fileData)
                let localOffset = UInt32(archive.count)

                archive.appendLE(UInt32(0x04034B50))
                archive.appendLE(UInt16(20))
                archive.appendLE(UInt16(0x0800))
                archive.appendLE(UInt16(0))
                archive.appendLE(UInt16(0))
                archive.appendLE(UInt16(0))
                archive.appendLE(crc)
                archive.appendLE(size)
                archive.appendLE(size)
                archive.appendLE(UInt16(nameData.count))
                archive.appendLE(UInt16(0))
                archive.append(nameData)
                archive.append(fileData)

                centralEntries.append(
                    CentralEntry(nameData: nameData, crc32: crc, size: size, localHeaderOffset: localOffset)
                )
            }
        }

        let centralOffset = UInt32(archive.count)
        for entry in centralEntries {
            archive.appendLE(UInt32(0x02014B50))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0x0800))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(entry.crc32)
            archive.appendLE(entry.size)
            archive.appendLE(entry.size)
            archive.appendLE(UInt16(entry.nameData.count))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt32(0))
            archive.appendLE(entry.localHeaderOffset)
            archive.append(entry.nameData)
        }

        let centralSize = UInt32(archive.count) - centralOffset
        archive.appendLE(UInt32(0x06054B50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(centralEntries.count))
        archive.appendLE(UInt16(centralEntries.count))
        archive.appendLE(centralSize)
        archive.appendLE(centralOffset)
        archive.appendLE(UInt16(0))

        try archive.write(to: destinationURL, options: .atomic)
    }

    private static func crc32(of data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(crc & 1))
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask)
            }
        }
        return ~crc
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}
