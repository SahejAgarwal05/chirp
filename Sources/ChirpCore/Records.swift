import Foundation

public struct DeviceRecord: Identifiable, Codable {
    public var id: UUID
    public var name: String?
    public var label: String
    public var firstSeen: Date
    public var lastSeen: Date
    public var firstCandidateSeen: Date?
    public var lastCandidateData: Data?
    public var latestManufacturerData: Data?
    public var latestKind: AdvertisementKind
    public var connectable: Bool?
    public var packetCount: Int
    public var sampleCount: Int
    public var unavailableCount: Int
    public var currentRSSI: Int?
    public var lastSignalAt: Date?
    public var history: [SignalSample]

    public init(id: UUID, name: String?, at date: Date) {
        self.id = id
        self.name = name
        label = ""
        firstSeen = date
        lastSeen = date
        latestKind = .missing
        packetCount = 0
        sampleCount = 0
        unavailableCount = 0
        history = []
    }

    public var isCandidate: Bool { firstCandidateSeen != nil }
    public var displayName: String {
        if !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return label }
        return name.flatMap { $0.isEmpty ? nil : $0 } ?? "Unnamed"
    }

    public mutating func observe(name: String?, manufacturerData: Data?, connectable: Bool?, rssi: Int, at date: Date) {
        if let name, !name.isEmpty { self.name = name }
        lastSeen = date
        packetCount += 1
        latestManufacturerData = manufacturerData
        latestKind = AdvertisementParser.classify(manufacturerData)
        self.connectable = connectable
        if latestKind == .findMy {
            if firstCandidateSeen == nil { firstCandidateSeen = date }
            lastCandidateData = manufacturerData
        }
        guard SignalAnalysis.validRSSI(rssi) else {
            currentRSSI = nil
            unavailableCount += 1
            return
        }
        currentRSSI = rssi
        lastSignalAt = date
        sampleCount += 1
        history.append(SignalSample(timestamp: date, rssi: rssi))
        // Only the graph cache is bounded. The separate observation log retains every callback.
        history.removeAll { date.timeIntervalSince($0.timestamp) > 300 }
    }
}

public struct Observation: Codable {
    public var sessionID: UUID
    public var candidateID: UUID
    public var timestamp: Date
    public var name: String?
    public var rssi: Int?
    public var kind: AdvertisementKind
    public var manufacturerData: Data?
    public var connectable: Bool?

    public init(sessionID: UUID, candidateID: UUID, timestamp: Date, name: String?, rawRSSI: Int, manufacturerData: Data?, connectable: Bool?) {
        self.sessionID = sessionID
        self.candidateID = candidateID
        self.timestamp = timestamp
        self.name = name
        rssi = SignalAnalysis.validRSSI(rawRSSI) ? rawRSSI : nil
        kind = AdvertisementParser.classify(manufacturerData)
        self.manufacturerData = manufacturerData
        self.connectable = connectable
    }
}

public struct RoomMeasurement: Identifiable, Codable {
    public var id: UUID
    public var sessionID: UUID
    public var candidateID: UUID
    public var candidateLabel: String
    public var spot: String
    public var startedAt: Date
    public var endedAt: Date
    public var requestedDuration: TimeInterval
    public var completion: String
    public var sampleCount: Int
    public var medianRSSI: Double?
    public var variation: Double?

    public init(sessionID: UUID, candidateID: UUID, candidateLabel: String, spot: String, startedAt: Date,
                endedAt: Date, requestedDuration: TimeInterval, completion: String, samples: [SignalSample]) {
        id = UUID()
        self.sessionID = sessionID
        self.candidateID = candidateID
        self.candidateLabel = candidateLabel
        self.spot = spot
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.requestedDuration = requestedDuration
        self.completion = completion
        let values = samples.filter { $0.timestamp >= startedAt && $0.timestamp <= endedAt && SignalAnalysis.validRSSI($0.rssi) }.map(\.rssi)
        sampleCount = values.count
        medianRSSI = SignalAnalysis.median(values)
        variation = SignalAnalysis.variation(values)
    }
}

public struct CaptureArchive: Codable {
    public var version = 1
    public var sessionID = UUID()
    public var startedAt = Date()
    public var devices: [DeviceRecord] = []
    public var observations: [Observation] = []
    public var measurements: [RoomMeasurement] = []
    public init() {}
}
