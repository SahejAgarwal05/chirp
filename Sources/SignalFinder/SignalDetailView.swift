import AppKit
import Charts
import SwiftUI
#if SWIFT_PACKAGE
import SignalCore
#endif

struct SignalDetailView: View {
    @ObservedObject var store: BluetoothStore
    let device: DeviceRecord

    private var recent: [SignalSample] {
        SignalAnalysis.recent(device.history, now: store.now, window: store.smoothingWindow)
    }
    private var median: Double? { SignalAnalysis.median(recent.map(\.rssi)) }
    private var fresh: Bool {
        store.isScanning && device.lastSignalAt.map { store.now.timeIntervalSince($0) <= SignalAnalysis.staleAfter } == true
    }
    private var trend: SignalTrend {
        fresh ? SignalAnalysis.trend(device.history, now: store.now, window: store.smoothingWindow) : .insufficient
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("SELECTED SIGNAL").font(.caption.weight(.semibold)).tracking(1)
                Spacer()
                Text(fresh ? "FRESH" : store.isScanning ? "STALE" : "PAUSED")
                    .font(.caption.weight(.bold)).foregroundStyle(fresh ? .teal : .orange)
            }.foregroundStyle(.secondary)
            TextField("Manual label", text: Binding(get: { device.label }, set: { store.setLabel($0, for: device.id) }))
                .textFieldStyle(.roundedBorder).help("Give this identifier a manual label. A label does not verify its identity.")
                .accessibilityLabel("Manual candidate label")
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(fresh ? rssiText(median) : "—")
                    .font(.system(size: 68, weight: .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(fresh ? .teal : .secondary)
                Text("dBm").font(.title3).foregroundStyle(.secondary)
            }
            SignalBars(value: fresh ? median : nil)
                .frame(height: 24).accessibilityLabel(fresh ? "Signal median \(rssiText(median)) dBm" : "Signal is not live")
            VStack(alignment: .leading, spacing: 5) {
                Text("Rolling median · \(Int(store.smoothingWindow)) seconds").font(.callout.weight(.medium))
                Text("\(recent.count) samples in window · \(device.sampleCount) valid total").font(.caption).foregroundStyle(.secondary)
                Text("Valid RSSI: \(elapsedText(since: device.lastSignalAt, now: store.now))")
                    .font(.caption).foregroundStyle(fresh ? Color.secondary : Color.orange)
                if !fresh, let median {
                    Text("Historical window median: \(rssiText(median)) dBm").font(.caption).foregroundStyle(.secondary)
                }
                if device.currentRSSI == nil {
                    Text("Latest packet: RSSI unavailable (127 ignored)").font(.caption).foregroundStyle(.orange)
                }
            }
            Divider()
            Label(trend.rawValue, systemImage: trend == .strengthening ? "arrow.up.right" : trend == .weakening ? "arrow.down.right" : "waveform.path")
                .font(.callout.weight(.medium)).foregroundStyle(fresh ? .primary : .secondary)
            Text("Trend needs ≥6 samples across the window, ≥3 in each half, and a fresh reading. Changes under 3 dB count as steady.")
                .font(.caption2).foregroundStyle(.secondary)
            Divider()
            VStack(alignment: .leading, spacing: 5) {
                Text(device.id.uuidString).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Text("Session identifier · macOS peripheral UUID").font(.caption2).foregroundStyle(.secondary)
                Text("Last detected \(device.lastSeen.formatted(date: .abbreviated, time: .standard))")
                    .font(.caption).foregroundStyle(.secondary)
                Text("\(device.packetCount) packets · \(device.unavailableCount) unavailable RSSI")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).card()
    }
}

private struct SignalBars: View {
    let value: Double?
    var body: some View {
        GeometryReader { proxy in
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<24) { index in
                    let fraction = value.map { min(1, max(0, ($0 + 105) / 70)) } ?? 0
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Double(index) / 24 < fraction ? Color.teal : Color.secondary.opacity(0.13))
                        .frame(width: max(1, (proxy.size.width - 92) / 24), height: 7 + Double(index) * 0.7)
                }
            }.frame(height: proxy.size.height, alignment: .bottom)
        }
    }
}

private struct GraphPoint: Identifiable {
    let sample: SignalSample
    let segment: Int
    var id: UUID { sample.id }
}

struct SignalHistoryView: View {
    let device: DeviceRecord
    let now: Date
    let isScanning: Bool

    private var graphPoints: [GraphPoint] {
        let samples = SignalAnalysis.recent(device.history, now: now, window: 120)
        var previous: Date?
        var segment = 0
        return samples.map { sample in
            if let previous, sample.timestamp.timeIntervalSince(previous) > SignalAnalysis.staleAfter { segment += 1 }
            previous = sample.timestamp
            return GraphPoint(sample: sample, segment: segment)
        }
    }

    private var yDomain: ClosedRange<Double> {
        let values = graphPoints.map { Double($0.sample.rssi) }
        return min(-100, (values.min() ?? -100) - 5)...max(-35, (values.max() ?? -35) + 5)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Signal history").font(.headline)
                Spacer()
                Text("Raw RSSI · last 2 minutes").font(.caption).foregroundStyle(.secondary)
            }
            Chart(graphPoints) { point in
                LineMark(x: .value("Time", point.sample.timestamp), y: .value("RSSI", point.sample.rssi), series: .value("Reception segment", point.segment))
                    .foregroundStyle(isScanning ? Color.teal.opacity(0.7) : Color.gray.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                PointMark(x: .value("Time", point.sample.timestamp), y: .value("RSSI", point.sample.rssi))
                    .foregroundStyle(isScanning ? .teal : .gray).symbolSize(10)
            }
            .chartXScale(domain: now.addingTimeInterval(-120)...now)
            .chartYScale(domain: yDomain)
            .chartYAxisLabel("dBm · stronger ↑")
            .chartXAxis { AxisMarks(values: .stride(by: .second, count: 30)) { _ in
                AxisGridLine(); AxisValueLabel(format: .dateTime.minute().second())
            } }
            .frame(height: 185)
            .overlay {
                if graphPoints.isEmpty { Text("Waiting for recent, valid RSSI samples").font(.callout).foregroundStyle(.secondary) }
            }
            Text("Less negative = stronger. Gaps over 10 seconds are left disconnected.")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(18).card()
    }
}

struct AdvertisementView: View {
    let device: DeviceRecord
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Manufacturer data").font(.headline)
                Spacer()
                Text(device.latestManufacturerData.map { "\($0.count) bytes" } ?? "Missing")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(AdvertisementParser.hex(device.latestManufacturerData), forType: .string)
                    copied = true
                } label: { Label(copied ? "Copied" : "Copy Hex", systemImage: "doc.on.doc") }
                    .disabled(device.latestManufacturerData == nil)
            }
            Text(device.latestKind.rawValue + " · " + (device.connectable.map { $0 ? "Connectable" : "Nonconnectable" } ?? "Connectability unknown"))
                .font(.caption).foregroundStyle(.secondary)
            Text(device.latestManufacturerData.map { $0.isEmpty ? "(empty data)" : AdvertisementParser.hex($0) } ?? "No manufacturer data in the latest callback.")
                .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 7))
            if device.isCandidate && device.latestKind != .findMy, let last = device.lastCandidateData {
                Text("Previously matched on this identifier: \(AdvertisementParser.hex(last))")
                    .font(.system(.caption2, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Text("Match: 4C 00 12 19 + 25 body bytes = 29 bytes. The outer 1E FF header is not part of CoreBluetooth manufacturer data.")
                .font(.caption2).foregroundStyle(.secondary)
        }.padding(18).card()
        .onChange(of: device.latestManufacturerData) { _, _ in copied = false }
    }
}
