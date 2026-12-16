#if os(macOS)
import Foundation
import RealityKit

/// Quality presets. Detail is the main lever on a Mac: iPhone reconstruction is capped
/// far below what `.full`, `.raw` or a high custom polygon budget produce here.
public enum ReconstructionPreset: String, CaseIterable, Sendable, Identifiable {
    /// Minutes. Checks that the capture aligns before spending an hour on it.
    case preview
    /// Dense geometry, cheap textures: what a slicer needs.
    case print
    /// Unsimplified mesh. Slow and very large; for small or highly detailed objects.
    case printMax
    /// Balanced mesh with full PBR textures, for looking at rather than printing.
    case visual

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .preview: "Preview"
        case .print: "Print (1M polygons)"
        case .printMax: "Print max (raw)"
        case .visual: "Visual (textured)"
        }
    }

    var detail: PhotogrammetrySession.Request.Detail {
        switch self {
        case .preview: .preview
        case .print: .custom
        case .printMax: .raw
        case .visual: .full
        }
    }

    func apply(to configuration: inout PhotogrammetrySession.Configuration) {
        guard self == .print else { return }
        var spec = PhotogrammetrySession.Configuration.CustomDetailSpecification()
        spec.maximumPolygonCount = 1_000_000
        spec.outputTextureMaps = [.diffuseColor]
        spec.maximumTextureDimension = .twoK
        configuration.customDetailSpecification = spec
    }
}

public struct ReconstructionOptions: Sendable {
    public var preset: ReconstructionPreset = .print
    /// Captures from the iPhone app are taken in order around the object; telling the
    /// session so speeds up alignment and reduces mismatches. Use unordered for loose photo sets.
    public var sequential = true
    /// Helps low-texture objects (plain plastic, ceramics) at the cost of time.
    public var highFeatureSensitivity = false
    /// Removes the background. Turn off when it cuts into the object, typically for
    /// photo sets without depth data.
    public var objectMasking = true

    public init() {}
}

public enum ReconstructionEvent: Sendable {
    case progress(fraction: Double, stage: String?, remaining: TimeInterval?)
    case skippedImage(Int)
    case warning(String)
}

extension PhotogrammetrySession.Output.ProcessingStage {
    public var title: String {
        switch self {
        case .preProcessing: "Preparing images"
        case .imageAlignment: "Aligning images"
        case .pointCloudGeneration: "Building point cloud"
        case .meshGeneration: "Building mesh"
        case .textureMapping: "Applying texture"
        case .optimization: "Optimizing model"
        @unknown default: "Processing"
        }
    }
}

public enum ReconstructionError: Error, LocalizedError {
    case unsupported
    case noModel
    case cancelled
    case session(PhotogrammetrySession.Error)

    public var errorDescription: String? {
        switch self {
        case .session(.invalidImages(let url)): "No usable images in \(url.path)."
        case .session(.invalidOutput(let url)): "Cannot write the model to \(url.path)."
        case .session(.insufficientStorage(let bytes)):
            "Not enough disk space: needs \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))."
        case .session(let error):
            "Reconstruction failed (\(error)). The images may not overlap enough to align."
        case .unsupported: "Photogrammetry is not supported on this Mac."
        case .noModel: "Reconstruction finished without producing a model."
        case .cancelled: "Reconstruction was cancelled."
        }
    }
}

public enum Reconstructor {
    public static var isSupported: Bool { PhotogrammetrySession.isSupported }

    private static func makeSession(
        input: URL, configuration: PhotogrammetrySession.Configuration
    ) throws -> PhotogrammetrySession {
        do {
            return try PhotogrammetrySession(input: input, configuration: configuration)
        } catch let error as PhotogrammetrySession.Error {
            throw ReconstructionError.session(error)
        }
    }

    /// Runs one reconstruction and writes a USDZ to `output`.
    public static func run(
        scan: ScanFolder, output: URL, options: ReconstructionOptions,
        onEvent: @escaping @Sendable (ReconstructionEvent) -> Void
    ) async throws -> URL {
        guard isSupported else { throw ReconstructionError.unsupported }
        var configuration = PhotogrammetrySession.Configuration()
        configuration.sampleOrdering = options.sequential ? .sequential : .unordered
        configuration.featureSensitivity = options.highFeatureSensitivity ? .high : .normal
        configuration.isObjectMaskingEnabled = options.objectMasking
        configuration.checkpointDirectory = scan.checkpoint
        options.preset.apply(to: &configuration)

        try FileManager.default.createDirectory(
            at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        // The session refuses to overwrite; a re-run with the same preset replaces the old model.
        try? FileManager.default.removeItem(at: output)
        nonisolated(unsafe) let session = try makeSession(input: scan.images, configuration: configuration)

        return try await withTaskCancellationHandler {
            try session.process(requests: [.modelFile(url: output, detail: options.preset.detail)])
            var result: URL?
            for try await event in session.outputs {
                switch event {
                case .requestProgress(_, let fraction):
                    onEvent(.progress(fraction: fraction, stage: nil, remaining: nil))
                case .requestProgressInfo(_, let info):
                    onEvent(.progress(
                        fraction: -1, stage: info.processingStage?.title,
                        remaining: info.estimatedRemainingTime))
                case .requestComplete(_, .modelFile(let url)):
                    result = url
                case .requestError(_, let error as PhotogrammetrySession.Error):
                    throw ReconstructionError.session(error)
                case .requestError(_, let error):
                    throw error
                case .invalidSample(let id, let reason):
                    onEvent(.warning("Image \(id) ignored: \(reason)"))
                case .skippedSample(let id):
                    onEvent(.skippedImage(id))
                case .automaticDownsampling:
                    onEvent(.warning("Images were downsampled to fit in memory; detail will be lower."))
                case .stitchingIncomplete:
                    onEvent(.warning(
                        "Not all images could be stitched together. Capture more overlap or try high feature sensitivity."))
                case .processingCancelled:
                    throw ReconstructionError.cancelled
                case .processingComplete:
                    guard let result else { throw ReconstructionError.noModel }
                    return result
                default:
                    break
                }
            }
            guard let result else { throw ReconstructionError.noModel }
            return result
        } onCancel: {
            session.cancel()
        }
    }
}
#endif
