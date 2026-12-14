import AppKit
import SwiftUI
import UniformTypeIdentifiers
#if SWIFT_PACKAGE
import SignalCore
#endif

@MainActor
final class AppUninstaller: ObservableObject {
    @Published var showingConfirmation = false
    @Published private(set) var isBusy = false
    @Published private(set) var appWasRemoved = false
    @Published private(set) var errorMessage: String?

    func present() {
        errorMessage = nil
        showingConfirmation = true
    }

    func uninstall(store: BluetoothStore, removeSavedData: Bool) {
        guard !isBusy, !appWasRemoved else { return }
        let runningURL = Bundle.main.bundleURL
        guard runningURL.pathExtension.lowercased() == "app" else {
            errorMessage = "Run the built .app to use this action. A command-line executable cannot uninstall the project."
            return
        }
        errorMessage = nil
        let panel = NSOpenPanel()
        panel.title = "Uninstall iPhone Signal Finder"
        panel.message = "Select this running copy of iPhone Signal Finder.app to authorize moving it to Trash."
        panel.prompt = "Move App to Trash"
        panel.directoryURL = runningURL.deletingLastPathComponent()
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = false
        isBusy = true
        panel.begin { [weak self] response in
            guard let self else { return }
            guard response == .OK, let selected = panel.url else {
                self.isBusy = false
                return
            }
            let hasScope = selected.startAccessingSecurityScopedResource()
            let verified: URL
            do {
                verified = try AppRemovalValidation.verify(selected: selected, running: runningURL,
                    selectedBundleID: Bundle(url: selected)?.bundleIdentifier)
            } catch {
                if hasScope { selected.stopAccessingSecurityScopedResource() }
                self.errorMessage = error.localizedDescription
                self.isBusy = false
                return
            }
            store.prepareToQuit()
            // Use Finder's Trash operation rather than deleting the app or launching a helper process.
            NSWorkspace.shared.recycle([verified]) { movedURLs, error in
                DispatchQueue.main.async {
                    if hasScope { selected.stopAccessingSecurityScopedResource() }
                    self.isBusy = false
                    if let error {
                        self.errorMessage = "Could not move the app to Trash: \(error.localizedDescription). Your saved data was kept."
                        return
                    }
                    guard !movedURLs.isEmpty else {
                        self.errorMessage = "macOS did not confirm removal. The app remains open and saved data was kept."
                        return
                    }
                    self.appWasRemoved = true
                    if removeSavedData {
                        do { try store.removeSavedSessionForUninstall() }
                        catch {
                            self.errorMessage = "The app is in Trash, but saved scan data could not be deleted: \(error.localizedDescription). You can quit now."
                            return
                        }
                    }
                    NSApplication.shared.terminate(nil)
                }
            }
        }
    }
}

struct UninstallView: View {
    @ObservedObject var store: BluetoothStore
    @ObservedObject var uninstaller: AppUninstaller
    @State private var removeSavedData = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Finish & Uninstall", systemImage: "trash").font(.title2.weight(.semibold))
            Text("Stop scanning, move this copy of iPhone Signal Finder to Trash, and quit.")
            Text("macOS will ask you to select the running app to allow removal. Export any observations you want to keep before continuing.")
                .font(.callout).foregroundStyle(.secondary)
            Toggle("Also delete saved observations, labels and room measurements", isOn: $removeSavedData)
                .disabled(store.isUIFixture || uninstaller.isBusy || uninstaller.appWasRemoved)
            Text(store.isUIFixture ? "Sample mode preserves your saved session." : "Saved scan data is kept unless you select the option above. Exported CSV files are kept.")
                .font(.caption).foregroundStyle(.secondary)
            if let message = uninstaller.errorMessage {
                Text(message).font(.callout).foregroundStyle(.red).textSelection(.enabled)
            }
            HStack {
                if uninstaller.isBusy { ProgressView().controlSize(.small) }
                Spacer()
                if uninstaller.appWasRemoved {
                    Button("Quit") { NSApplication.shared.terminate(nil) }
                } else {
                    Button("Cancel") { uninstaller.showingConfirmation = false }
                        .keyboardShortcut(.cancelAction).disabled(uninstaller.isBusy)
                    Button("Choose App & Uninstall…", role: .destructive) {
                        uninstaller.uninstall(store: store, removeSavedData: removeSavedData)
                    }.disabled(uninstaller.isBusy)
                }
            }
        }.padding(24).frame(width: 460)
            .interactiveDismissDisabled(uninstaller.isBusy)
            .onAppear { removeSavedData = false }
    }
}
