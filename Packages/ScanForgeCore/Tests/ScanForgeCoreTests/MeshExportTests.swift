import Foundation
import ModelIO
import Testing
@testable import ScanForgeCore

@Suite struct MeshExportTests {
    // A 10 cm cube in Object Capture's convention: metres, Y up, base at y = 0.
    let cube: TriangleMesh = {
        let allocator = MDLMeshBufferDataAllocator()
        let box = MDLMesh(
            boxWithExtent: [0.1, 0.1, 0.1], segments: [1, 1, 1],
            inwardNormals: false, geometryType: .triangles, allocator: allocator)
        var mesh = TriangleMesh(mdlMesh: box, transform: matrix_identity_float4x4)
        mesh.vertices = mesh.vertices.map { $0 + SIMD3(0.3, 0.05, -0.2) }
        return mesh
    }()

    @Test func crc32MatchesReferenceValue() {
        #expect(CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926)
    }

    @Test func printPreparationConvertsToMillimetresZUpOnTheBed() {
        let printable = cube.preparedForPrinting()
        let bounds = printable.bounds
        #expect(abs(bounds.size.x - 100) < 0.01)
        #expect(abs(bounds.size.y - 100) < 0.01)
        #expect(abs(bounds.size.z - 100) < 0.01)
        #expect(abs(bounds.min.z) < 0.001)
        #expect(abs(bounds.center.x) < 0.01)
        #expect(abs(bounds.center.y) < 0.01)
    }

    @Test func printPreparationAppliesExtraScale() {
        let printable = cube.preparedForPrinting(scale: 0.5)
        #expect(abs(printable.bounds.size.z - 50) < 0.01)
    }

    /// Photo sets without LiDAR depth come out at an arbitrary scale; the user fixes it by
    /// entering one real measurement.
    @Test func scaleForLongestSideSetsRealSize() {
        var stretched = cube
        stretched.vertices = stretched.vertices.map { $0 * SIMD3(4, 1, 1) }
        let scale = stretched.scale(toLongestSide: 80)
        let size = stretched.preparedForPrinting(scale: scale).bounds.size
        #expect(abs(size.x - 80) < 0.01)
        #expect(abs(size.z - 20) < 0.01)
    }

    @Test func binarySTLHasHeaderCountAndFiftyBytesPerTriangle() {
        let data = STLWriter.data(for: cube)
        #expect(cube.triangleCount == 12)
        #expect(data.count == 84 + 12 * 50)
        let count = data.subdata(in: 80..<84).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        #expect(UInt32(littleEndian: count) == 12)
    }

    @Test func threeMFIsAValidZipWithModelPart() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("3mf")
        defer { try? FileManager.default.removeItem(at: url) }
        try ThreeMFWriter.data(for: cube.preparedForPrinting()).write(to: url)

        let listing = try run("/usr/bin/unzip", ["-l", url.path])
        #expect(listing.contains("3D/3dmodel.model"))
        #expect(listing.contains("[Content_Types].xml"))
        #expect(listing.contains("_rels/.rels"))
        #expect(try run("/usr/bin/unzip", ["-t", url.path]).contains("No errors"))

        let model = try run("/usr/bin/unzip", ["-p", url.path, "3D/3dmodel.model"])
        #expect(model.contains("unit=\"millimeter\""))
        #expect(model.components(separatedBy: "<triangle ").count - 1 == 12)
    }

    @Test func loaderReadsMeshFilesWrittenByModelIO() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("cube.obj")
        let asset = MDLAsset()
        asset.add(MDLMesh(
            boxWithExtent: [0.1, 0.2, 0.3], segments: [1, 1, 1], inwardNormals: false,
            geometryType: .triangles, allocator: MDLMeshBufferDataAllocator()))
        try asset.export(to: url)

        let loaded = try MeshLoader.load(url)
        #expect(loaded.triangleCount == 12)
        #expect(abs(loaded.bounds.size.y - 0.2) < 0.0001)
    }

    private func run(_ tool: String, _ args: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: out, as: UTF8.self)
    }
}
