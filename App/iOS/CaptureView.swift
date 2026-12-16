import RealityKit
import SwiftUI

struct CaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model = CaptureModel()

    var body: some View {
        ZStack {
            if let session = model.session {
                switch session.state {
                case .finishing, .completed:
                    FinishedView(model: model) { dismiss() }
                default:
                    ObjectCaptureView(session: session)
                        .ignoresSafeArea()
                    CaptureOverlay(model: model, session: session) {
                        model.cancel()
                        dismiss()
                    }
                }
            } else {
                ProgressView()
            }
        }
        .task { model.start() }
        .alert("Capture failed", isPresented: .constant(model.errorMessage != nil)) {
            Button("Close") {
                model.cancel()
                dismiss()
            }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct CaptureOverlay: View {
    let model: CaptureModel
    let session: ObjectCaptureSession
    let onCancel: () -> Void

    var body: some View {
        VStack {
            HStack {
                Button("Cancel", action: onCancel)
                Spacer()
                if session.state == .capturing {
                    Text("Pass \(model.passes) · \(session.numberOfShotsTaken)/\(session.maximumNumberOfInputImages)")
                        .monospacedDigit()
                }
            }
            .padding().background(.ultraThinMaterial)

            if let message = session.feedback.compactMap(\.message).first {
                Text(message).padding(8).background(.thinMaterial, in: .capsule)
            }
            Spacer()
            controls
                .buttonStyle(.borderedProminent)
                .padding(.bottom, 32)
        }
    }

    @ViewBuilder private var controls: some View {
        switch session.state {
        case .ready:
            VStack {
                Text("Put the object on a plain, non-reflective surface with space to walk around it.")
                    .multilineTextAlignment(.center).padding().background(.thinMaterial, in: .rect(cornerRadius: 12))
                Button("Continue") { _ = session.startDetecting() }
            }
        case .detecting:
            VStack {
                Text("Fit the box tightly around the object.").padding(8).background(.thinMaterial, in: .capsule)
                HStack {
                    Button("Reset") { _ = session.resetDetection() }.buttonStyle(.bordered)
                    Button("Start Capture") { session.startCapturing() }
                }
            }
        case .capturing:
            if session.userCompletedScanPass {
                PassCompleteControls(model: model, session: session)
            } else {
                Text("Walk slowly around the object, keeping it centred.")
                    .padding(8).background(.thinMaterial, in: .capsule)
            }
        default:
            EmptyView()
        }
    }
}

/// Three passes at different heights plus a flipped pass for the underside give the
/// reconstruction enough overlap to produce a closed, printable mesh.
private struct PassCompleteControls: View {
    let model: CaptureModel
    let session: ObjectCaptureSession

    var body: some View {
        VStack(spacing: 12) {
            Text(model.passes < 3
                ? "Pass \(model.passes) done. Three passes at different heights work best."
                : "Pass \(model.passes) done. Flip the object to capture its underside, or finish.")
                .multilineTextAlignment(.center).padding().background(.thinMaterial, in: .rect(cornerRadius: 12))
            Button("Another pass, different height") { model.newPass(flipped: false) }
            Button("Flip object, then scan again") { model.newPass(flipped: true) }
            Button("Finish") { session.finish() }.tint(.green)
        }
    }
}

private struct FinishedView: View {
    let model: CaptureModel
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            if let location = model.savedLocation {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 56)).foregroundStyle(.green)
                Text("\(model.scan?.imageCount ?? 0) images saved").font(.headline)
                Text(location).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Text("Open ScanForge on your Mac to build the model.").multilineTextAlignment(.center)
                Button("Done", action: onDone).buttonStyle(.borderedProminent)
            } else {
                ProgressView("Saving…")
            }
        }
        .padding()
    }
}
