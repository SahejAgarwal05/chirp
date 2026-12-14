import AppKit
import SwiftUI
#if SWIFT_PACKAGE
import SignalCore
#endif

func rssiText(_ value: Double?) -> String {
    value.map { String(format: "%.1f", $0) } ?? "—"
}

func elapsedText(since date: Date?, now: Date) -> String {
    guard let date else { return "Never" }
    let seconds = max(0, Int(now.timeIntervalSince(date)))
    if seconds < 1 { return "Just now" }
    if seconds < 60 { return "\(seconds)s ago" }
    if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s ago" }
    return "\(seconds / 3600)h ago"
}

struct ContentView: View {
    @ObservedObject var store: BluetoothStore
    @ObservedObject var uninstaller: AppUninstaller
    @State private var allDevices = false
    @State private var showingClearConfirmation = false

    private var visibleRows: [DeviceRecord] { store.deviceRows.filter { allDevices || $0.isCandidate } }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    bluetoothBanner
                    if let notice = store.notice {
                        Label(notice, systemImage: "info.circle")
                            .font(.callout).foregroundStyle(store.isUIFixture ? .orange : .secondary)
                    }
                    deviceSection
                    if let selected = store.selected {
                        HStack(alignment: .top, spacing: 18) {
                            SignalDetailView(store: store, device: selected)
                                .frame(width: 350)
                            VStack(alignment: .leading, spacing: 16) {
                                SignalHistoryView(device: selected, now: store.now, isScanning: store.isScanning)
                                AdvertisementView(device: selected)
                            }.frame(maxWidth: .infinity)
                        }
                        .id(selected.id)
                        MeasurementView(store: store, device: selected)
                    } else {
                        VStack(spacing: 10) {
                            Image(systemName: "waveform.path").font(.system(size: 36)).foregroundStyle(.teal)
                            Text("Choose a candidate to follow its signal").font(.title3.weight(.medium))
                            Text("Look for a repeatable increase in RSSI as you move between spots.")
                                .foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity).padding(30).card()
                    }
                    limitations
                }.padding(24)
            }
            Divider()
            HStack {
                Label("On this Mac only", systemImage: "lock.shield")
                Text("· No connections, account or backend")
                Spacer()
                Text("\(store.observations.count.formatted()) observations · \(store.measurements.count) measurements")
                Button("Finish & Uninstall…") { uninstaller.present() }
                    .buttonStyle(.borderless)
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 24).padding(.vertical, 10)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $uninstaller.showingConfirmation) {
            UninstallView(store: store, uninstaller: uninstaller)
        }
        .alert("Clear this saved session?", isPresented: $showingClearConfirmation) {
            Button("Cancel", role: .cancel) {}
            Button("Clear Results", role: .destructive) { store.clearResults() }
        } message: {
            Text("This removes all devices, labels, observations and room measurements from this Mac. Export CSV files first if you want to keep them.")
        }
        .alert("iPhone Signal Finder", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK") { store.errorMessage = nil }
        } message: { Text(store.errorMessage ?? "") }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSImage(named: NSImage.applicationIconName) ?? NSImage())
                .resizable().scaledToFit().frame(width: 52, height: 52)
                .accessibilityLabel("iPhone Signal Finder logo")
            VStack(alignment: .leading, spacing: 4) {
                Text("iPhone Signal Finder").font(.title2.weight(.semibold))
                Text("Follow the signal. Search one spot at a time.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 16)
            Button { store.startScan() } label: { Label("Start Scan", systemImage: "play.fill") }
                .buttonStyle(.borderedProminent)
                .disabled(store.isScanning || store.scanRequested || store.isUIFixture)
            Button { store.stopScan() } label: { Label("Stop Scan", systemImage: "stop.fill") }
                .disabled(!store.isScanning && !store.scanRequested)
            Menu {
                Button("Observations CSV…") { store.export(measurementsOnly: false) }
                    .disabled(store.observations.isEmpty)
                Button("Measurements CSV…") { store.export(measurementsOnly: true) }
                    .disabled(store.measurements.isEmpty)
            } label: { Label("Export", systemImage: "square.and.arrow.up") }
                .fixedSize()
            Button("Clear Results") { showingClearConfirmation = true }
                .disabled(store.devices.isEmpty && store.measurements.isEmpty)
        }.padding(.horizontal, 24).padding(.vertical, 20)
    }

    private var bluetoothBanner: some View {
        HStack(spacing: 12) {
            Circle().fill(store.isScanning ? Color.teal : Color.secondary).frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 3) {
                Text(store.isUIFixture ? "Sample data" : store.isScanning ? "Scanning nearby BLE advertisements" : store.availability.title)
                    .font(.headline)
                Text(store.availability.instruction).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if [.off, .denied, .restricted].contains(store.availability) {
                Button("Open System Settings") { store.openBluetoothSettings() }
            }
            Text(store.isScanning ? "LIVE" : "PAUSED")
                .font(.caption.weight(.bold)).tracking(1)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background((store.isScanning ? Color.teal : .secondary).opacity(0.12), in: Capsule())
                .foregroundStyle(store.isScanning ? .teal : .secondary)
        }.padding(14).card()
    }

    private var deviceSection: some View {
        let newIDs = store.newlyAppearingIDs
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Picker("Devices", selection: $allDevices) {
                    Text("Find My candidates (\(store.candidateCount))").tag(false)
                    Text("All Devices (\(store.devices.count))").tag(true)
                }.pickerStyle(.segmented).frame(width: 410)
                Spacer()
                Picker("Median window", selection: $store.smoothingWindow) {
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                    Text("20 seconds").tag(20.0)
                    Text("30 seconds").tag(30.0)
                    Text("60 seconds").tag(60.0)
                }.frame(width: 230)
            }
            ZStack {
                Table(visibleRows, selection: $store.selectedID) {
                    TableColumn("Name / label") { device in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 5) {
                                Text(device.displayName).lineLimit(1)
                                if newIDs.contains(device.id) {
                                    Text("NEW").font(.system(size: 9, weight: .bold)).foregroundStyle(.orange)
                                }
                            }
                            Text(device.isCandidate ? "Find My candidate" : device.latestKind.rawValue)
                                .font(.caption2).foregroundStyle(device.isCandidate ? .teal : .secondary)
                        }
                    }.width(min: 170, ideal: 240)
                    TableColumn("Session identifier") { device in
                        Text(String(device.id.uuidString.prefix(8))).font(.system(.callout, design: .monospaced))
                            .help(device.id.uuidString)
                    }.width(min: 110, ideal: 135)
                    TableColumn("RSSI") { device in
                        Text(device.currentRSSI.map { "\($0) dBm" } ?? "—")
                            .monospacedDigit().foregroundStyle(isFresh(device) ? .primary : .secondary)
                    }.width(85)
                    TableColumn("Median") { device in
                        let values = SignalAnalysis.recent(device.history, now: store.now, window: store.smoothingWindow)
                        Text(rssiText(SignalAnalysis.median(values.map(\.rssi))))
                            .monospacedDigit().foregroundStyle(isFresh(device) ? .teal : .secondary)
                    }.width(70)
                    TableColumn("Samples") { device in Text(device.sampleCount.formatted()).monospacedDigit() }.width(65)
                    TableColumn("Last detection") { device in
                        Text(elapsedText(since: device.lastSeen, now: store.now))
                            .foregroundStyle(store.now.timeIntervalSince(device.lastSeen) > SignalAnalysis.staleAfter ? .orange : .secondary)
                    }.width(min: 90, ideal: 110)
                    TableColumn("Status") { device in
                        Text(!store.isScanning ? "Paused" : isFresh(device) ? "Fresh" : "Stale")
                            .font(.caption).foregroundStyle(isFresh(device) ? .teal : .secondary)
                    }.width(60)
                }.frame(height: 205)
                if visibleRows.isEmpty {
                    VStack(spacing: 5) {
                        Text(store.isScanning ? "Listening for advertisements…" : "Ready when you are").font(.headline)
                        Text(allDevices ? "All advertisements delivered by macOS appear here, including unnamed devices."
                             : "No matching packets yet. Other advertisements appear in All Devices.")
                            .font(.callout).foregroundStyle(.secondary)
                    }.padding().allowsHitTesting(false)
                }
            }.clipShape(RoundedRectangle(cornerRadius: 8))
            if !newIDs.isEmpty, let selected = store.selected {
                Label("\(selected.displayName) was last detected \(elapsedText(since: selected.lastSeen, now: store.now).lowercased()). New candidates are marked NEW for manual review; identifiers are kept separate.", systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(.orange)
            }
            Text("A candidate may be an iPhone, AirTag or another Find My device. This signature does not establish ownership or identify an iPhone 16.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func isFresh(_ device: DeviceRecord) -> Bool {
        store.isScanning && device.lastSignalAt.map { store.now.timeIntervalSince($0) <= SignalAnalysis.staleAfter } == true
    }

    private var limitations: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("Read the signal as a relative clue", systemImage: "info.circle").font(.callout.weight(.semibold))
            Text("Less negative RSSI means a stronger signal: −50 dBm is stronger than −80 dBm. Walls, objects and orientation affect reception. Keep the Mac’s orientation consistent when comparing rooms.")
            Text("Detection requires your phone to still be broadcasting and macOS to deliver its advertisement. No results cannot establish that the phone is absent or that its battery reserve is exhausted. This app cannot wake or ring a dead phone, prove ownership, or provide distance, direction, floor or GPS location.")
        }.font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
    }
}

extension View {
    func card() -> some View {
        background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.07)))
    }
}
