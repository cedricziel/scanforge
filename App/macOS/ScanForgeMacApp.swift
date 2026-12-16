import ScanForgeCore
import SwiftUI

@main
struct ScanForgeMacApp: App {
    @State private var library = LibraryModel()

    var body: some SwiftUI.Scene {
        WindowGroup {
            ContentView()
                .environment(library)
                .frame(minWidth: 900, minHeight: 600)
        }
    }
}

@MainActor @Observable
final class LibraryModel {
    private(set) var iCloudScans: [ScanFolder] = []
    private(set) var openedFolders: [ScanFolder] = []
    private(set) var iCloudAvailable = false

    func reload() async {
        let cloud = await Task.detached { ScanLibrary.iCloudScans() }.value
        iCloudAvailable = cloud != nil
        iCloudScans = cloud.map(ScanFolder.list(in:)) ?? []
    }

    func open(_ url: URL) -> ScanFolder {
        // The sandbox only grants the folder the user picked; access lasts until the app quits.
        _ = url.startAccessingSecurityScopedResource()
        let scan = ScanFolder(root: url)
        if !openedFolders.contains(scan) { openedFolders.insert(scan, at: 0) }
        return scan
    }
}

struct ContentView: View {
    @Environment(LibraryModel.self) private var library
    @State private var selection: ScanFolder?
    @State private var importing = false

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("iCloud") {
                    if !library.iCloudAvailable {
                        Text("iCloud Drive unavailable").foregroundStyle(.secondary)
                    }
                    ForEach(library.iCloudScans) { Text($0.name).tag($0) }
                }
                if !library.openedFolders.isEmpty {
                    Section("Opened") {
                        ForEach(library.openedFolders) { Text($0.name).tag($0) }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
            .toolbar {
                Button("Open Folder…", systemImage: "folder") { importing = true }
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await library.reload() } }
            }
        } detail: {
            if let selection {
                ScanDetailView(scan: selection).id(selection)
            } else {
                ContentUnavailableView(
                    "No scan selected", systemImage: "cube.transparent",
                    description: Text("Capture with ScanForge on iPhone, or open a folder of photos."))
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { selection = library.open(url) }
        }
        .task { await library.reload() }
    }
}
