import Foundation

public struct SignalSample: Codable, Identifiable, Equatable {
    public var id: UUID
    public var timestamp: Date
    public var rssi: Int

    public init(timestamp: Date, rssi: Int, id: UUID = UUID()) {
        self.id = id
        self.timestamp = timestamp
        self.rssi = rssi
    }
}

public enum SignalTrend: String {
    case strengthening = "Strengthening"
    case weakening = "Weakening"
    case steady = "Steady"
    case insufficient = "Collecting recent samples"
}

public enum SignalAnalysis {
    public static let staleAfter: TimeInterval = 10

    public static func validRSSI(_ value: Int) -> Bool { value != 127 }

    public static func median(_ values: [Int]) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (Double(sorted[middle - 1]) + Double(sorted[middle])) / 2
            : Double(sorted[middle])
    }

    public static func recent(_ samples: [SignalSample], now: Date, window: TimeInterval) -> [SignalSample] {
        samples.filter { $0.timestamp <= now && now.timeIntervalSince($0.timestamp) <= window && validRSSI($0.rssi) }
    }

    /// Compare medians of two temporal halves, each with at least three readings.
    /// Require coverage in both halves and a fresh final reading; a packet burst is insufficient.
    public static func trend(_ samples: [SignalSample], now: Date, window: TimeInterval) -> SignalTrend {
        let recent = recent(samples, now: now, window: window)
        guard recent.count >= 6,
              let first = recent.map(\.timestamp).min(),
              let last = recent.map(\.timestamp).max(),
              now.timeIntervalSince(last) <= staleAfter,
              last.timeIntervalSince(first) >= max(4, window * 0.5) else { return .insufficient }
        let midpoint = now.addingTimeInterval(-window / 2)
        let older = recent.filter { $0.timestamp < midpoint }
        let newer = recent.filter { $0.timestamp >= midpoint }
        guard older.count >= 3, newer.count >= 3,
              let a = median(older.map(\.rssi)), let b = median(newer.map(\.rssi)) else { return .insufficient }
        if b - a >= 3 { return .strengthening }
        if b - a <= -3 { return .weakening }
        return .steady
    }

    /// Population standard deviation in dB. Nil for fewer than two readings.
    public static func variation(_ values: [Int]) -> Double? {
        guard values.count >= 2 else { return nil }
        let mean = values.map(Double.init).reduce(0, +) / Double(values.count)
        return sqrt(values.map { pow(Double($0) - mean, 2) }.reduce(0, +) / Double(values.count))
    }
}
