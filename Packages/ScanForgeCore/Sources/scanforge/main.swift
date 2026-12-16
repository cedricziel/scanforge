import Foundation
import ScanForgeCore

let usage = """
    usage:
      scanforge reconstruct <scan-or-photo-folder> [--preset preview|print|printMax|visual]
                            [--unordered] [--high-sensitivity] [--no-masking] [--out model.usdz]
      scanforge export <model.usdz> [--format stl|3mf] [--scale 1.0] [--out file]
      scanforge info <model>
    """

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
    exit(1)
}

var args = Array(CommandLine.arguments.dropFirst())
@MainActor func flag(_ name: String) -> Bool {
    guard let i = args.firstIndex(of: name) else { return false }
    args.remove(at: i)
    return true
}
@MainActor func option(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    let value = args[i + 1]
    args.removeSubrange(i...(i + 1))
    return value
}
func describe(_ mesh: TriangleMesh, unit: String, decimals: Int = 1) -> String {
    let s = mesh.bounds.size
    let f = "%.\(decimals)f"
    return String(format: "%d triangles, \(f) × \(f) × \(f) %@", mesh.triangleCount, s.x, s.y, s.z, unit)
}

guard let command = args.first else { fail(usage) }
args.removeFirst()

switch command {
case "reconstruct":
    var options = ReconstructionOptions()
    if let raw = option("--preset") {
        guard let preset = ReconstructionPreset(rawValue: raw) else { fail(usage) }
        options.preset = preset
    }
    options.sequential = !flag("--unordered")
    options.highFeatureSensitivity = flag("--high-sensitivity")
    options.objectMasking = !flag("--no-masking")
    let out = option("--out")
    guard let path = args.first else { fail(usage) }
    let scan = ScanFolder(root: URL(fileURLWithPath: path))
    guard scan.imageCount > 0 else { fail("error: no images in \(scan.images.path)") }
    let output = out.map { URL(fileURLWithPath: $0) } ?? scan.modelURL(for: options.preset)
    print("\(scan.imageCount) images, preset \(options.preset.rawValue), checkpoint: \(scan.checkpoint != nil)")
    let started = Date()
    do {
        let url = try await Reconstructor.run(scan: scan, output: output, options: options) { event in
            switch event {
            case .progress(let fraction, let stage, let remaining):
                var line = fraction >= 0 ? String(format: "%5.1f%%", fraction * 100) : "      "
                if let stage { line += " \(stage)" }
                if let remaining { line += String(format: " (~%.0fs left)", remaining) }
                print(line)
            case .warning(let message):
                print("warning: \(message)")
            }
        }
        let mesh = try MeshLoader.load(url)
        print(String(format: "done in %.0fs: %@", Date().timeIntervalSince(started), url.path))
        print(describe(mesh.preparedForPrinting(), unit: "mm"))
    } catch {
        fail("error: \(error.localizedDescription)")
    }

case "export":
    let format = PrintFormat(rawValue: option("--format") ?? "stl") ?? .stl
    let scale = Float(option("--scale") ?? "1") ?? 1
    let out = option("--out")
    guard let path = args.first else { fail(usage) }
    let input = URL(fileURLWithPath: path)
    do {
        let mesh = try MeshLoader.load(input).preparedForPrinting(scale: scale)
        let output = out.map { URL(fileURLWithPath: $0) }
            ?? input.deletingPathExtension().appendingPathExtension(format.rawValue)
        try format.data(for: mesh, name: input.deletingPathExtension().lastPathComponent).write(to: output)
        print("\(output.path): \(describe(mesh, unit: "mm"))")
    } catch {
        fail("error: \(error.localizedDescription)")
    }

case "info":
    guard let path = args.first else { fail(usage) }
    do {
        let mesh = try MeshLoader.load(URL(fileURLWithPath: path))
        print("as stored: \(describe(mesh, unit: "units", decimals: 4))")
        print("for print: \(describe(mesh.preparedForPrinting(), unit: "mm"))")
    } catch {
        fail("error: \(error.localizedDescription)")
    }

default:
    fail(usage)
}
