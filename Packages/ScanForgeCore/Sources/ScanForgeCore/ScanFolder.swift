import Foundation

/// On-disk layout of a scan, shared by the iPhone app (writes) and the Mac app (reads):
///
///     <name>/Images/      photos with depth and gravity, written by ObjectCaptureSession
///     <name>/Checkpoint/  the iPhone's alignment checkpoint, reused to speed up the Mac
///     <name>/Models/      reconstructions
///
/// A plain folder of photos also works: its images are the input and models go into `Models/`.
public struct ScanFolder: Sendable, Hashable, Identifiable {
    public let root: URL
    public var id: URL { root }

    public init(root: URL) { self.root = root }

    public var name: String { root.lastPathComponent }

    public var images: URL {
        let nested = root.appendingPathComponent("Images", isDirectory: true)
        return FileManager.default.fileExists(atPath: nested.path) ? nested : root
    }

    public var checkpoint: URL? {
        let url = root.appendingPathComponent("Checkpoint", isDirectory: true)
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        return contents.isEmpty ? nil : url
    }

    public var models: URL { root.appendingPathComponent("Models", isDirectory: true) }

    /// Below this, Object Capture usually lacks the overlap for a detailed model.
    public static let recommendedImageCount = 60

    public var imageCount: Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: images, includingPropertiesForKeys: nil)) ?? []
        return files.filter { Self.imageExtensions.contains($0.pathExtension.lowercased()) }.count
    }

    #if os(macOS)
    public func modelURL(for preset: ReconstructionPreset) -> URL {
        models.appendingPathComponent("\(name)-\(preset.rawValue).usdz")
    }
    #endif

    public var existingModels: [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: models, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "usdz" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static let imageExtensions: Set<String> = ["heic", "jpg", "jpeg", "png", "tif", "tiff", "dng"]

    /// Creates a fresh, timestamped scan inside `library`.
    public static func create(in library: URL, date: Date = .now) throws -> ScanFolder {
        let stamp = date.formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false).timeSeparator(.omitted))
        let scan = ScanFolder(root: library.appendingPathComponent("Scan \(stamp)", isDirectory: true))
        for dir in ["Images", "Checkpoint", "Models"] {
            try FileManager.default.createDirectory(
                at: scan.root.appendingPathComponent(dir, isDirectory: true), withIntermediateDirectories: true)
        }
        return scan
    }

    /// Scans in `library`, newest first.
    public static func list(in library: URL) -> [ScanFolder] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: library, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .map(ScanFolder.init(root:))
    }
}

public enum ScanLibrary {
    public static let containerIdentifier = "iCloud.com.cedricziel.scanforge"

    /// `Documents/Scans` in the shared iCloud container, so iPhone captures show up on the
    /// Mac and in iCloud Drive. Blocks on first call; call off the main thread.
    public static func iCloudScans() -> URL? {
        FileManager.default.url(forUbiquityContainerIdentifier: containerIdentifier)?
            .appendingPathComponent("Documents/Scans", isDirectory: true)
    }

    public static func localScans() -> URL {
        URL.documentsDirectory.appendingPathComponent("Scans", isDirectory: true)
    }
}
