import RealityKit
import ScanForgeCore
import SwiftUI

@main
struct ScanForgeApp: App {
    var body: some SwiftUI.Scene {
        WindowGroup {
            LibraryView()
        }
    }
}

struct LibraryView: View {
    @State private var scans: [ScanFolder] = []
    @State private var iCloudAvailable = false
    @State private var capturing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if !ObjectCaptureSession.isSupported {
                        Label("Object Capture needs an iPhone or iPad with LiDAR.", systemImage: "exclamationmark.triangle")
                    }
                    Label(
                        iCloudAvailable
                            ? "Finished scans move to iCloud Drive › ScanForge. Open them in ScanForge on your Mac."
                            : "iCloud is off. Scans stay on this device under Files › On My iPhone › ScanForge.",
                        systemImage: iCloudAvailable ? "icloud" : "iphone")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Scans") {
                    if scans.isEmpty {
                        Text("No scans yet").foregroundStyle(.secondary)
                    }
                    ForEach(scans) { scan in
                        VStack(alignment: .leading) {
                            Text(scan.name)
                            Text("\(scan.imageCount) images").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("ScanForge")
            .toolbar {
                Button("New Scan", systemImage: "camera.viewfinder") { capturing = true }
                    .disabled(!ObjectCaptureSession.isSupported)
            }
            .fullScreenCover(isPresented: $capturing, onDismiss: { Task { await reload() } }) {
                CaptureView()
            }
            .task { await reload() }
            .refreshable { await reload() }
        }
    }

    private func reload() async {
        let cloud = await Task.detached { ScanLibrary.iCloudScans() }.value
        iCloudAvailable = cloud != nil
        scans = ([cloud, ScanLibrary.localScans()].compactMap { $0 }).flatMap(ScanFolder.list(in:))
    }
}
