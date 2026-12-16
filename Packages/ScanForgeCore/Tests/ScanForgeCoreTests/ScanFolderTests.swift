import Foundation
import Testing
@testable import ScanForgeCore

@Suite struct ScanFolderTests {
    let library = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    @Test func createdScanUsesImagesSubfolderAndHasNoCheckpointUntilWritten() throws {
        defer { try? FileManager.default.removeItem(at: library) }
        let scan = try ScanFolder.create(in: library)
        #expect(scan.images.lastPathComponent == "Images")
        #expect(scan.checkpoint == nil)

        try Data().write(to: scan.root.appendingPathComponent("Checkpoint/state"))
        #expect(scan.checkpoint != nil)
    }

    @Test func plainPhotoFolderIsItsOwnInputAndCountsOnlyImages() throws {
        defer { try? FileManager.default.removeItem(at: library) }
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        for name in ["a.HEIC", "b.jpg", "notes.txt"] {
            try Data().write(to: library.appendingPathComponent(name))
        }
        let scan = ScanFolder(root: library)
        #expect(scan.images == library)
        #expect(scan.imageCount == 2)
    }
}
