import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct iPhoneSignalFinderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = BluetoothStore()
    @StateObject private var uninstaller = AppUninstaller()

    var body: some Scene {
        Window("iPhone Signal Finder", id: "main") {
            ContentView(store: store, uninstaller: uninstaller)
                .frame(minWidth: 1060, minHeight: 760)
                .tint(.teal)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    store.prepareToQuit()
                }
        }
        .defaultSize(width: 1280, height: 960)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("Finish & Uninstall…") { uninstaller.present() }
                Divider()
            }
            CommandMenu("Scan") {
                Button("Start Scan") { store.startScan() }.keyboardShortcut("r")
                    .disabled(store.isScanning || store.scanRequested || store.isUIFixture)
                Button("Stop Scan") { store.stopScan() }.keyboardShortcut(".")
                    .disabled(!store.isScanning && !store.scanRequested)
                Divider()
                Button("Export Observations…") { store.export(measurementsOnly: false) }
                Button("Export Measurements…") { store.export(measurementsOnly: true) }
            }
        }
    }
}
