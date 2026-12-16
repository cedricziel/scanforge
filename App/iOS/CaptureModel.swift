import Foundation
import RealityKit
import ScanForgeCore
import SwiftUI

/// Drives one guided capture. The iPhone only takes the photos (with LiDAR depth and
/// gravity, which give real-world scale and clean masks); reconstruction runs on the Mac
/// at a detail level the phone cannot reach.
@MainActor @Observable
final class CaptureModel {
    private(set) var session: ObjectCaptureSession?
    private(set) var scan: ScanFolder?
    private(set) var passes = 1
    private(set) var savedLocation: String?
    var errorMessage: String?

    func start() {
        guard session == nil else { return }
        do {
            let scan = try ScanFolder.create(in: ScanLibrary.localScans())
            var configuration = ObjectCaptureSession.Configuration()
            configuration.checkpointDirectory = scan.root.appendingPathComponent("Checkpoint", isDirectory: true)
            configuration.isOverCaptureEnabled = true
            let session = ObjectCaptureSession()
            session.start(imagesDirectory: scan.images, configuration: configuration)
            self.scan = scan
            self.session = session
            Task { await observe(session) }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func newPass(flipped: Bool) {
        flipped ? session?.beginNewScanPassAfterFlip() : session?.beginNewScanPass()
        passes += 1
    }

    func cancel() {
        session?.cancel()
        if let scan { try? FileManager.default.removeItem(at: scan.root) }
    }

    private func observe(_ session: ObjectCaptureSession) async {
        for await state in session.stateUpdates {
            switch state {
            case .completed:
                await moveToICloud()
            case .failed(let error):
                if case ObjectCaptureSession.Error.cancelled = error { return }
                errorMessage = error.localizedDescription
            default:
                break
            }
        }
    }

    private func moveToICloud() async {
        guard let scan else { return }
        let root = scan.root
        savedLocation = await Task.detached { () -> String in
            guard let cloud = ScanLibrary.iCloudScans() else { return "On My iPhone › ScanForge › Scans" }
            do {
                try FileManager.default.createDirectory(at: cloud, withIntermediateDirectories: true)
                try FileManager.default.setUbiquitous(
                    true, itemAt: root, destinationURL: cloud.appendingPathComponent(root.lastPathComponent))
                return "iCloud Drive › ScanForge › Scans"
            } catch {
                return "On My iPhone › ScanForge › Scans (iCloud upload failed: \(error.localizedDescription))"
            }
        }.value
    }
}

extension ObjectCaptureSession.Feedback {
    var message: String? {
        switch self {
        case .objectTooClose: "Move back"
        case .objectTooFar: "Move closer"
        case .movingTooFast: "Slow down"
        case .environmentLowLight: "More light helps"
        case .environmentTooDark: "Too dark"
        case .outOfFieldOfView: "Point at the object"
        case .objectNotFlippable: "This object should not be flipped"
        case .overCapturing: "Enough images here; move on"
        case .objectNotDetected: "Object not detected"
        @unknown default: nil
        }
    }
}
