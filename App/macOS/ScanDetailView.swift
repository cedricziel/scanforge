import AppKit
import RealityKit
import ScanForgeCore
import SwiftUI

@MainActor @Observable
final class ReconstructionModel {
    let scan: ScanFolder
    var options = ReconstructionOptions()
    private(set) var running = false
    private(set) var fraction = 0.0
    private(set) var stage: String?
    private(set) var remaining: TimeInterval?
    private(set) var warnings: [String] = []
    private(set) var skippedImages: [Int] = []
    private(set) var models: [URL] = []
    private(set) var downloading = false
    var errorMessage: String?
    private var task: Task<Void, Never>?

    init(scan: ScanFolder) {
        self.scan = scan
        options.sequential = scan.checkpoint != nil || scan.images.lastPathComponent == "Images"
        models = scan.existingModels
    }

    func start() {
        running = true
        fraction = 0
        warnings = []
        skippedImages = []
        stage = nil
        remaining = nil
        errorMessage = nil
        let scan = scan, options = options
        task = Task {
            defer { running = false }
            do {
                downloading = true
                try await ICloudDownloader.download(scan.root)
                downloading = false
                _ = try await Reconstructor.run(
                    scan: scan, output: scan.modelURL(for: options.preset), options: options
                ) { event in
                    Task { @MainActor in self.handle(event) }
                }
                models = scan.existingModels
            } catch is CancellationError {
            } catch ReconstructionError.cancelled {
            } catch {
                errorMessage = error.localizedDescription
            }
            downloading = false
        }
    }

    func cancel() { task?.cancel() }

    private func handle(_ event: ReconstructionEvent) {
        switch event {
        case .progress(let fraction, let stage, let remaining):
            if fraction >= 0 { self.fraction = fraction }
            if let stage { self.stage = stage }
            if let remaining { self.remaining = remaining }
        case .skippedImage(let id):
            if !skippedImages.contains(id) { skippedImages.append(id) }
        case .warning(let message):
            if !warnings.contains(message) { warnings.append(message) }
        }
    }
}

struct ScanDetailView: View {
    @State private var model: ReconstructionModel

    init(scan: ScanFolder) {
        _model = State(initialValue: ReconstructionModel(scan: scan))
    }

    var body: some View {
        @Bindable var model = model
        HSplitView {
            Form {
                Section(model.scan.name) {
                    LabeledContent("Images") {
                        Text("\(imageCount)")
                        if imageCount < ScanFolder.recommendedImageCount {
                            Text("Few images: aim for \(ScanFolder.recommendedImageCount) or more")
                        }
                    }
                    LabeledContent("iPhone checkpoint", value: model.scan.checkpoint == nil ? "none" : "yes, reused")
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([model.scan.root]) }
                }
                Section("Reconstruction") {
                    Picker("Quality", selection: $model.options.preset) {
                        ForEach(ReconstructionPreset.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Images taken in order", isOn: $model.options.sequential)
                    Toggle("High feature sensitivity (plain surfaces)", isOn: $model.options.highFeatureSensitivity)
                    Toggle("Remove background", isOn: $model.options.objectMasking)
                    if model.running {
                        ProgressView(value: model.fraction) {
                            Text(model.downloading ? "Downloading from iCloud…" : (model.stage ?? "Starting…"))
                        } currentValueLabel: {
                            if let remaining = model.remaining {
                                Text("about \(Duration.seconds(remaining).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated))) left")
                            }
                        }
                        Button("Cancel", role: .cancel) { model.cancel() }
                    } else {
                        Button("Reconstruct") { model.start() }
                            .keyboardShortcut(.defaultAction)
                            .disabled(model.scan.imageCount == 0 || !Reconstructor.isSupported)
                    }
                    if !model.skippedImages.isEmpty {
                        DisclosureGroup {
                            Text("Photogrammetry sample IDs \(model.skippedImages.sorted().map(String.init).formatted(.list(type: .and))). "
                                + "Skipped images are usually blurry or overlap too little with their neighbours.")
                                .font(.callout).foregroundStyle(.secondary)
                        } label: {
                            Label("\(model.skippedImages.count) of \(imageCount) images skipped", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                        }
                    }
                    ForEach(model.warnings, id: \.self) { Label($0, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                    if let error = model.errorMessage { Label(error, systemImage: "xmark.octagon").foregroundStyle(.red) }
                }
                Section("Tips") {
                    Text("Start with Preview to check the capture aligns, then run Print. If parts of the object are missing, turn off Remove background. If the result is lumpy or fails on plain objects, turn on High feature sensitivity.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .frame(minWidth: 320, idealWidth: 360, maxWidth: 420, maxHeight: .infinity)

            ModelsPane(models: model.models)
                .frame(minWidth: 400, maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var imageCount: Int { model.scan.imageCount }
}

private struct ModelsPane: View {
    let models: [URL]
    @State private var selected: URL?

    var body: some View {
        VStack(spacing: 0) {
            if models.isEmpty {
                ContentUnavailableView("No model yet", systemImage: "cube", description: Text("Run a reconstruction."))
            } else {
                Picker("Model", selection: $selected) {
                    ForEach(models, id: \.self) { Text($0.lastPathComponent).tag(Optional($0)) }
                }
                .padding()
                if let selected {
                    ModelPreview(url: selected).id(selected)
                }
            }
        }
        .onAppear { selected = selected ?? models.last }
        .onChange(of: models) { selected = models.last }
    }
}

private struct ModelPreview: View {
    let url: URL
    @State private var mesh: TriangleMesh?
    @State private var longestSide: Double?
    @State private var status: String?

    var body: some View {
        VStack {
            RealityView { content in
                guard let entity = try? await Entity(contentsOf: url) else { return }
                let bounds = entity.visualBounds(relativeTo: nil)
                let largest = max(bounds.extents.x, bounds.extents.y, bounds.extents.z, 0.0001)
                entity.scale = .init(repeating: 0.3 / largest)
                entity.position = -bounds.center * entity.scale
                content.add(entity)
            }
            .realityViewCameraControls(.orbit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Form {
                if let mesh {
                    let size = mesh.preparedForPrinting(scale: scale).bounds.size
                    LabeledContent("Size for printing", value: String(format: "%.1f × %.1f × %.1f mm", size.x, size.y, size.z))
                    LabeledContent("Triangles", value: mesh.triangleCount.formatted())
                }
                TextField("Longest side (mm)", value: $longestSide, format: .number, prompt: Text("as captured"))
                    .help("LiDAR captures from iPhone have real size. Photo-only sets do not: measure the object and enter its longest side.")
                HStack {
                    ForEach(PrintFormat.allCases, id: \.self) { format in
                        Button("Export \(format.rawValue.uppercased())") { export(format) }
                    }
                    Button("Show USDZ") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
            }
            .formStyle(.grouped)
            .frame(height: 220)
        }
        .task {
            let url = url
            mesh = try? await Task.detached { try MeshLoader.load(url) }.value
        }
    }

    private var scale: Float {
        guard let mesh, let longestSide, longestSide > 0 else { return 1 }
        return mesh.scale(toLongestSide: Float(longestSide))
    }

    private func export(_ format: PrintFormat) {
        guard let mesh else { return }
        let output = url.deletingPathExtension().appendingPathExtension(format.rawValue)
        let printable = mesh.preparedForPrinting(scale: scale)
        let name = url.deletingPathExtension().lastPathComponent
        status = "Exporting…"
        Task {
            do {
                try await Task.detached { try format.data(for: printable, name: name).write(to: output) }.value
                status = "Saved \(output.lastPathComponent)"
                NSWorkspace.shared.activateFileViewerSelecting([output])
            } catch {
                status = error.localizedDescription
            }
        }
    }
}

/// iCloud keeps synced files as placeholders until asked for them.
enum ICloudDownloader {
    static func download(_ root: URL) async throws {
        let fm = FileManager.default
        guard fm.isUbiquitousItem(at: root) else { return }
        for _ in 0..<600 {
            let pending = placeholders(in: root)
            if pending.isEmpty { return }
            for url in pending { try? fm.startDownloadingUbiquitousItem(at: url) }
            try await Task.sleep(for: .seconds(1))
        }
    }

    private static func placeholders(in root: URL) -> [URL] {
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        var result: [URL] = []
        while let url = enumerator?.nextObject() as? URL {
            let name = url.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                result.append(url.deletingLastPathComponent().appendingPathComponent(real))
            }
        }
        return result
    }
}
