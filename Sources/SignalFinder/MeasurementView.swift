import SwiftUI
#if SWIFT_PACKAGE
import SignalCore
#endif

struct MeasurementView: View {
    @ObservedObject var store: BluetoothStore
    let device: DeviceRecord
    @State private var spot = ""
    @State private var duration = 60.0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Room-by-room measurements").font(.headline)
                Spacer()
                Text("Compared only within this identifier").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                TextField("Room or spot, e.g. Sofa · left side", text: $spot)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 360)
                    .disabled(store.activeMeasurement != nil)
                Picker("Duration", selection: $duration) {
                    Text("15 seconds").tag(15.0)
                    Text("30 seconds").tag(30.0)
                    Text("60 seconds").tag(60.0)
                    Text("120 seconds").tag(120.0)
                }.frame(width: 200).disabled(store.activeMeasurement != nil)
                Button { store.startMeasurement(spot: spot, duration: duration) } label: {
                    Label("Record Spot", systemImage: "record.circle")
                }.buttonStyle(.borderedProminent)
                    .disabled(!store.isScanning || !device.isCandidate || store.activeMeasurement != nil || spot.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Spacer()
            }
            if let active = store.activeMeasurement {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("Recording \(active.spot) · \(active.candidateLabel)", systemImage: "record.circle.fill").foregroundStyle(.teal)
                        Text("\(max(0, Int(ceil(active.deadline.timeIntervalSince(store.now)))))s left · \(active.samples.count) samples")
                            .monospacedDigit().foregroundStyle(.secondary)
                        Spacer()
                        Button("Finish Early") { store.finishMeasurement() }
                    }.font(.callout)
                    ProgressView(value: min(active.duration, max(0, store.now.timeIntervalSince(active.startedAt))), total: active.duration)
                }
            } else {
                Text("Stay still during each recording. Default: 60 seconds. Variation is the standard deviation of valid RSSI readings; compare spots using similar durations and orientation.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if store.selectedMeasurements.isEmpty {
                Text("No measurements for this identifier yet. Start scanning, name a spot, then record.")
                    .font(.callout).foregroundStyle(.secondary).padding(.vertical, 12)
            } else {
                Table(store.selectedMeasurements) {
                    TableColumn("Room / spot") { measurement in
                        HStack {
                            Text(measurement.spot)
                            if isStrongest(measurement) {
                                Label("Strongest", systemImage: "star.fill").font(.caption).foregroundStyle(.teal)
                            }
                        }
                    }.width(min: 150, ideal: 250)
                    TableColumn("Recorded") { measurement in
                        Text(measurement.startedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption)
                    }.width(min: 130, ideal: 170)
                    TableColumn("Samples") { measurement in Text("\(measurement.sampleCount)") }.width(65)
                    TableColumn("Median dBm") { measurement in Text(rssiText(measurement.medianRSSI)).monospacedDigit() }.width(90)
                    TableColumn("Variation dB") { measurement in Text(rssiText(measurement.variation)).monospacedDigit() }.width(90)
                    TableColumn("Status") { measurement in
                        Text(measurement.sampleCount == 0 ? "\(measurement.completion) · no samples" : measurement.completion).font(.caption)
                    }.width(min: 130, ideal: 170)
                }.frame(height: min(220, CGFloat(store.selectedMeasurements.count) * 30 + 35))
                Text("Strongest marks the highest median among completed measurements with samples. Early or interrupted measurements are retained but excluded from this highlight. Differences can reflect noise; repeat close results.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(18).card()
    }

    private func isStrongest(_ measurement: RoomMeasurement) -> Bool {
        measurement.completion == "Completed" && measurement.medianRSSI != nil && measurement.medianRSSI == store.strongestMedian
    }
}
