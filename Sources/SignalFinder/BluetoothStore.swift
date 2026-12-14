import AppKit
import Combine
import CoreBluetooth
import Foundation
import UniformTypeIdentifiers
#if SWIFT_PACKAGE
import SignalCore
#endif

struct ActiveMeasurement {
    let candidateID: UUID
    let candidateLabel: String
    let spot: String
    let startedAt: Date
    let duration: TimeInterval
    var samples: [SignalSample] = []
    var deadline: Date { startedAt.addingTimeInterval(duration) }
}

enum BluetoothAvailability {
    case idle, waiting, ready, off, denied, restricted, unsupported, resetting, unknown

    var title: String {
        switch self {
        case .idle: return "Ready to request Bluetooth access"
        case .waiting: return "Checking Bluetooth…"
        case .ready: return "Bluetooth is on"
        case .off: return "Bluetooth is off"
        case .denied: return "Bluetooth access denied"
        case .restricted: return "Bluetooth access restricted"
        case .unsupported: return "Bluetooth LE is unsupported"
        case .resetting: return "Bluetooth is resetting"
        case .unknown: return "Bluetooth state is unknown"
        }
    }

    var instruction: String {
        switch self {
        case .idle: return "Start Scan requests access, then listens to advertisements nearby."
        case .waiting: return "Allow iPhone Signal Finder in the macOS Bluetooth permission prompt."
        case .ready: return "Move slowly, pause in each spot, and compare repeated readings."
        case .off: return "Turn Bluetooth on in Control Center or System Settings, then press Start Scan."
        case .denied: return "Open System Settings → Privacy & Security → Bluetooth, allow iPhone Signal Finder, then reopen the app."
        case .restricted: return "Bluetooth is restricted by this Mac’s policy. Ask the Mac administrator to allow access."
        case .unsupported: return "This Mac does not report Bluetooth LE support. Use a Mac with supported Bluetooth hardware."
        case .resetting: return "Wait for Bluetooth to recover, then press Start Scan again."
        case .unknown: return "Wait for the Bluetooth state update. If it persists, restart Bluetooth or the Mac."
        }
    }
}

@MainActor
final class BluetoothStore: NSObject, ObservableObject, @preconcurrency CBCentralManagerDelegate {
    @Published private(set) var availability: BluetoothAvailability = .idle
    @Published private(set) var isScanning = false
    @Published private(set) var scanRequested = false
    @Published var selectedID: UUID?
    @Published var smoothingWindow: Double = 10
    @Published private(set) var now = Date()
    @Published private(set) var activeMeasurement: ActiveMeasurement?
    @Published var errorMessage: String?
    @Published private(set) var notice: String?

    private(set) var devices: [UUID: DeviceRecord] = [:]
    private(set) var observations: [Observation] = []
    private(set) var measurements: [RoomMeasurement] = []
    private(set) var sessionID = UUID()
    private var startedAt = Date()
    private var manager: CBCentralManager?
    private var timer: AnyCancellable?
    private var dirty = false
    private var archiveWritesEnabled = true
    private var lastSave = Date()
    private let diskQueue = DispatchQueue(label: "com.local.iphonesignalfinder.archive", qos: .utility)
    private let archiveURL: URL
    private let observationLimit = 250_000
    let isUIFixture: Bool

    override init() {
        isUIFixture = CommandLine.arguments.contains("--ui-fixture")
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        archiveURL = support.appendingPathComponent("com.local.iphonesignalfinder", isDirectory: true).appendingPathComponent("session.json")
        super.init()
        if isUIFixture { loadFixture() } else { restore() }
        timer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect().sink { [weak self] date in
            self?.tick(date)
        }
    }

    var selected: DeviceRecord? { selectedID.flatMap { devices[$0] } }
    var candidateCount: Int { devices.values.filter(\.isCandidate).count }
    var deviceRows: [DeviceRecord] { devices.values.sorted { $0.firstSeen == $1.firstSeen ? $0.id.uuidString < $1.id.uuidString : $0.firstSeen < $1.firstSeen } }
    var selectedMeasurements: [RoomMeasurement] { measurements.filter { $0.candidateID == selectedID }.sorted { $0.startedAt > $1.startedAt } }
    var strongestMedian: Double? {
        selectedMeasurements.filter { $0.completion == "Completed" }.compactMap(\.medianRSSI).max()
    }
    var newlyAppearingIDs: Set<UUID> {
        guard let selected, selected.isCandidate, now.timeIntervalSince(selected.lastSeen) > SignalAnalysis.staleAfter else { return [] }
        return Set(devices.values.filter {
            $0.id != selected.id && ($0.firstCandidateSeen.map { $0 > selected.lastSeen } ?? false)
        }.map(\.id))
    }

    func startScan() {
        guard !isUIFixture, observations.count < observationLimit else {
            if !isUIFixture { errorMessage = "The session reached 250,000 observations. Export the CSV files, then Clear Results to start a new session." }
            return
        }
        scanRequested = true
        notice = nil
        if manager == nil {
            availability = .waiting
            // A nil queue delivers all delegate events on the main queue.
            manager = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: false])
        } else if manager?.state == .poweredOn {
            beginScanningIfReady()
        } else {
            scanRequested = false
        }
    }

    private func beginScanningIfReady() {
        guard scanRequested, let manager, manager.state == .poweredOn else { return }
        // No service, name, connectability or manufacturer filter; no connections are made.
        manager.scanForPeripherals(withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        isScanning = manager.isScanning
    }

    func stopScan() {
        if manager?.state == .poweredOn { manager?.stopScan() }
        isScanning = false
        scanRequested = false
        if activeMeasurement != nil { finishMeasurement(status: "Interrupted: scan stopped", at: Date()) }
        persist()
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: availability = .ready
        case .poweredOff: availability = .off
        case .unauthorized: availability = CBManager.authorization == .restricted ? .restricted : .denied
        case .unsupported: availability = .unsupported
        case .resetting: availability = .resetting
        case .unknown: availability = .unknown
        @unknown default: availability = .unknown
        }
        if central.state == .poweredOn {
            beginScanningIfReady()
        } else {
            isScanning = false
            // Preserve the initial request while authorization/state is still being resolved.
            if central.state != .unknown {
                scanRequested = false
                if activeMeasurement != nil { finishMeasurement(status: "Interrupted: Bluetooth unavailable", at: Date()) }
            }
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard isScanning else { return }
        let timestamp = Date()
        if let active = activeMeasurement, timestamp >= active.deadline {
            finishMeasurement(status: "Completed", at: active.deadline)
        }
        ingest(id: peripheral.identifier,
               name: advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? peripheral.name,
               manufacturerData: advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
               connectable: (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue,
               rssi: RSSI.intValue, at: timestamp)
        if observations.count >= observationLimit {
            stopScan()
            notice = "Session limit reached (250,000 observations). Export, then clear to continue."
        }
    }

    private func ingest(id: UUID, name: String?, manufacturerData: Data?, connectable: Bool?, rssi: Int, at timestamp: Date) {
        var record = devices[id] ?? DeviceRecord(id: id, name: name, at: timestamp)
        record.observe(name: name, manufacturerData: manufacturerData, connectable: connectable, rssi: rssi, at: timestamp)
        devices[id] = record
        observations.append(Observation(sessionID: sessionID, candidateID: id, timestamp: timestamp,
            name: name, rawRSSI: rssi, manufacturerData: manufacturerData, connectable: connectable))
        if activeMeasurement?.candidateID == id, SignalAnalysis.validRSSI(rssi),
           let active = activeMeasurement, timestamp >= active.startedAt, timestamp <= active.deadline {
            activeMeasurement?.samples.append(SignalSample(timestamp: timestamp, rssi: rssi))
        }
        dirty = true
    }

    func setLabel(_ text: String, for id: UUID) {
        devices[id]?.label = String(text.prefix(120))
        dirty = true
        now = Date()
    }

    func startMeasurement(spot: String, duration: TimeInterval) {
        let trimmed = spot.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isScanning, let selected, selected.isCandidate, activeMeasurement == nil,
              !trimmed.isEmpty, (5...600).contains(duration) else { return }
        activeMeasurement = ActiveMeasurement(candidateID: selected.id, candidateLabel: selected.displayName,
            spot: String(trimmed.prefix(160)), startedAt: Date(), duration: duration)
        notice = nil
    }

    func finishMeasurement(status: String = "Stopped early", at date: Date = Date()) {
        guard let active = activeMeasurement else { return }
        let end = min(date, active.deadline)
        measurements.append(RoomMeasurement(sessionID: sessionID, candidateID: active.candidateID,
            candidateLabel: active.candidateLabel, spot: active.spot, startedAt: active.startedAt, endedAt: end,
            requestedDuration: active.duration, completion: status, samples: active.samples))
        activeMeasurement = nil
        dirty = true
        now = Date()
        persist()
    }

    func clearResults() {
        stopScan()
        devices = [:]
        observations = []
        measurements = []
        selectedID = nil
        sessionID = UUID()
        startedAt = Date()
        notice = nil
        dirty = true
        now = Date()
        persist()
    }

    private func tick(_ date: Date) {
        now = date
        if let active = activeMeasurement, date >= active.deadline {
            finishMeasurement(status: "Completed", at: active.deadline)
        }
        if dirty, date.timeIntervalSince(lastSave) >= 5 { persist() }
    }

    private func snapshot() -> CaptureArchive {
        var archive = CaptureArchive()
        archive.sessionID = sessionID
        archive.startedAt = startedAt
        archive.devices = Array(devices.values)
        archive.observations = observations
        archive.measurements = measurements
        return archive
    }

    private func restore() {
        guard FileManager.default.fileExists(atPath: archiveURL.path) else { return }
        do {
            let archive = try JSONDecoder().decode(CaptureArchive.self, from: Data(contentsOf: archiveURL))
            guard archive.version == 1 else { throw CocoaError(.coderReadCorrupt) }
            sessionID = archive.sessionID
            startedAt = archive.startedAt
            devices = Dictionary(archive.devices.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
            observations = archive.observations
            measurements = archive.measurements
            notice = "Restored the local session. Press Start Scan for fresh readings."
        } catch {
            errorMessage = "Could not read the saved session: \(error.localizedDescription). The original file is kept until you record new data."
        }
    }

    func persist(synchronously: Bool = false) {
        guard !isUIFixture, archiveWritesEnabled, dirty else { return }
        let archive = snapshot()
        let url = archiveURL
        dirty = false
        lastSave = Date()
        let write = {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(archive)
            try data.write(to: url, options: .atomic)
        }
        if synchronously {
            do { try diskQueue.sync(execute: write) }
            catch { errorMessage = "Could not save the session: \(error.localizedDescription)"; dirty = true }
        } else {
            diskQueue.async { [weak self] in
                do { try write() }
                catch {
                    let message = error.localizedDescription
                    DispatchQueue.main.async {
                        self?.errorMessage = "Could not save the session: \(message). Export a CSV to keep your data."
                        self?.dirty = true
                    }
                }
            }
        }
    }

    func prepareToQuit() {
        stopScan()
        // Wait for any asynchronous final save before process termination.
        diskQueue.sync {}
        persist(synchronously: true)
    }

    func removeSavedSessionForUninstall() throws {
        guard !isUIFixture else { return }
        prepareToQuit()
        try diskQueue.sync {
            if FileManager.default.fileExists(atPath: archiveURL.path) {
                try FileManager.default.removeItem(at: archiveURL)
            }
        }
        // The normal quit handler must not recreate a session the user chose to delete.
        archiveWritesEnabled = false
        dirty = false
        timer?.cancel()
    }

    func export(measurementsOnly: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = measurementsOnly ? "signal-measurements.csv" : "signal-observations.csv"
        panel.canCreateDirectories = true
        let csv = measurementsOnly ? CSVExport.measurements(measurements) : CSVExport.observations(observations, labels: devices.mapValues(\.label))
        panel.begin { [weak self] result in
            guard result == .OK, let url = panel.url else { return }
            do { try csv.write(to: url, atomically: true, encoding: .utf8) }
            catch { self?.errorMessage = "CSV export failed: \(error.localizedDescription)" }
        }
    }

    func openBluetoothSettings() {
        let target = availability == .denied || availability == .restricted
            ? "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
            : "x-apple.systempreferences:com.apple.BluetoothSettings"
        if let url = URL(string: target) { NSWorkspace.shared.open(url) }
    }

    /// Explicit developer-only fixture. Never starts a radio scan or writes the local archive.
    private func loadFixture() {
        let reference = Date()
        let ids = (1...4).map { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0))! }
        let packet = Data([0x4C, 0x00, 0x12, 0x19] + Array(repeating: UInt8(0), count: 25))
        for index in 0..<80 {
            let timestamp = reference.addingTimeInterval(Double(index - 80))
            ingest(id: ids[0], name: nil, manufacturerData: packet, connectable: false,
                   rssi: -78 + index / 4 + (index % 5 - 2), at: timestamp)
            ingest(id: ids[1], name: "Nearby accessory", manufacturerData: packet, connectable: false, rssi: -85 + index % 4, at: timestamp)
        }
        ingest(id: ids[2], name: "Other Apple device", manufacturerData: Data([0x4C, 0x00, 0x10, 0x02]), connectable: true, rssi: -67, at: reference)
        ingest(id: ids[3], name: nil, manufacturerData: nil, connectable: false, rssi: 127, at: reference)
        devices[ids[0]]?.label = "My search candidate"
        selectedID = ids[0]
        notice = "SAMPLE DATA • Bluetooth is not scanning. Restart without --ui-fixture for real scanning."
    }
}
