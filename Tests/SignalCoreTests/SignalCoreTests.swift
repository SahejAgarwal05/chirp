import Foundation
#if canImport(XCTest) && !COMMAND_LINE_CHECKS
import XCTest
@testable import SignalCore
#endif

final class AdvertisementParserTests: XCTestCase {
    private var valid: Data { Data([0x4C, 0x00, 0x12, 0x19] + Array(repeating: UInt8(0xAB), count: 25)) }

    func testValidStandardOfflineAdvertisement() {
        XCTAssertEqual(valid.count, 29)
        XCTAssertEqual(AdvertisementParser.classify(valid), .findMy)
    }

    func testEveryTruncatedLengthIsRejectedWithoutCrashing() {
        for length in 0..<29 {
            XCTAssertNotEqual(AdvertisementParser.classify(Data(valid.prefix(length))), .findMy, "Length \(length)")
        }
    }

    func testExtraBytesAndWrongLengthMarkerAreRejected() {
        XCTAssertEqual(AdvertisementParser.classify(valid + Data([0])), .malformedFindMy)
        var wrong = valid
        wrong[3] = 0x18
        XCTAssertEqual(AdvertisementParser.classify(wrong), .malformedFindMy)
    }

    func testUnrelatedAppleNonAppleAndMissingData() {
        XCTAssertEqual(AdvertisementParser.classify(Data([0x4C, 0, 0x10, 0x02])), .otherApple)
        XCTAssertEqual(AdvertisementParser.classify(Data([0x06, 0, 0x12, 0x19])), .other)
        XCTAssertEqual(AdvertisementParser.classify(nil), .missing)
        XCTAssertEqual(AdvertisementParser.classify(Data()), .other)
        var wrong = valid
        wrong[2] = 0x13
        XCTAssertEqual(AdvertisementParser.classify(wrong), .otherApple)
    }

    func testOuterHeaderIsNotAcceptedOrStripped() {
        XCTAssertEqual(AdvertisementParser.classify(Data([0x1E, 0xFF]) + valid), .other)
    }

    func testHexPreservesExactBytesAndSlices() {
        XCTAssertEqual(AdvertisementParser.hex(Data([0, 0x4C, 0xFF, 0x01])), "00 4C FF 01")
        XCTAssertEqual(AdvertisementParser.hex(nil), "")
        let prefixed = Data([0xFF]) + valid
        XCTAssertEqual(AdvertisementParser.classify(prefixed.dropFirst()), .findMy)
    }
}

final class AppRemovalValidationTests: XCTestCase {
    func testAcceptsOnlyTheRunningAppWithItsExpectedIdentifier() throws {
        let running = URL(fileURLWithPath: "/Applications/iPhone Signal Finder.app")
        let result = try AppRemovalValidation.verify(selected: running, running: running,
            selectedBundleID: "com.local.iphonesignalfinder")
        XCTAssertEqual(result, running.standardizedFileURL.resolvingSymlinksInPath())
    }

    func testRejectsOtherCopiesFoldersExecutablesAndBundleIDs() {
        let running = URL(fileURLWithPath: "/Applications/iPhone Signal Finder.app")
        let correctID = "com.local.iphonesignalfinder"
        let cases: [(URL, URL, String?)] = [
            (URL(fileURLWithPath: "/Downloads/iPhone Signal Finder.app"), running, correctID),
            (URL(fileURLWithPath: "/Applications/Other.app"), running, correctID),
            (URL(fileURLWithPath: "/Applications"), running, correctID),
            (URL(fileURLWithPath: "/tmp/iPhoneSignalFinder"), running, correctID),
            (running, running, "com.example.other"),
            (running, running, nil),
            (running, URL(fileURLWithPath: "/tmp/command-line-build"), correctID),
            (URL(string: "https://example.com/iPhone.app")!, running, correctID)
        ]
        for (index, item) in cases.enumerated() {
            var rejected = false
            do { _ = try AppRemovalValidation.verify(selected: item.0, running: item.1, selectedBundleID: item.2) }
            catch { rejected = true }
            XCTAssertTrue(rejected, "Unsafe selection case \(index) must be rejected")
        }
    }
}

final class SignalAnalysisTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000)
    private func sample(_ age: Double, _ rssi: Int) -> SignalSample { SignalSample(timestamp: now.addingTimeInterval(-age), rssi: rssi) }

    func testMedianOddEvenAndOutlier() {
        XCTAssertEqual(SignalAnalysis.median([-80, -40, -70]), -70)
        XCTAssertEqual(SignalAnalysis.median([-80, -40, -70, -60]), -65)
        XCTAssertEqual(SignalAnalysis.median([-70, -71, -69, -20, -70]), -70)
        XCTAssertNil(SignalAnalysis.median([]))
    }

    func testTimeWindowRejectsExpiredFutureAndUnavailableSamples() {
        let result = SignalAnalysis.recent([sample(11, -80), sample(10, -70), sample(0, -60), sample(-1, -30), sample(1, 127)], now: now, window: 10)
        XCTAssertEqual(result.map(\.rssi), [-70, -60])
    }

    func testTrendRequiresCoverageCountFreshnessAndBothHalves() {
        let strong = [sample(9, -80), sample(8, -81), sample(7, -79), sample(4, -65), sample(2, -64), sample(0, -66)]
        XCTAssertEqual(SignalAnalysis.trend(strong, now: now, window: 10), .strengthening)
        let weak = strong.map { SignalSample(timestamp: $0.timestamp, rssi: -140 - $0.rssi) }
        XCTAssertEqual(SignalAnalysis.trend(weak, now: now, window: 10), .weakening)
        XCTAssertEqual(SignalAnalysis.trend(Array(strong.prefix(5)), now: now, window: 10), .insufficient)
        let burst = (0..<10).map { sample(Double($0) / 10, -70) }
        XCTAssertEqual(SignalAnalysis.trend(burst, now: now, window: 10), .insufficient)
        XCTAssertEqual(SignalAnalysis.trend(strong, now: now.addingTimeInterval(11), window: 60), .insufficient)
    }

    func testSteadyTrendAndVariation() {
        let steady = [9.0, 8, 7, 4, 2, 0].map { sample($0, -70) }
        XCTAssertEqual(SignalAnalysis.trend(steady, now: now, window: 10), .steady)
        XCTAssertEqual(SignalAnalysis.variation([-80, -60]), 10)
        XCTAssertEqual(SignalAnalysis.variation([-70, -70]), 0)
        XCTAssertNil(SignalAnalysis.variation([-70]))
    }

    func testUnavailableRSSIDoesNotEnterHistoryOrSampleCount() {
        var record = DeviceRecord(id: UUID(), name: nil, at: now)
        record.observe(name: nil, manufacturerData: nil, connectable: false, rssi: -65, at: now)
        record.observe(name: nil, manufacturerData: nil, connectable: false, rssi: 127, at: now.addingTimeInterval(1))
        XCTAssertEqual(record.sampleCount, 1)
        XCTAssertEqual(record.packetCount, 2)
        XCTAssertEqual(record.unavailableCount, 1)
        XCTAssertEqual(record.history.map(\.rssi), [-65])
        XCTAssertEqual(record.lastSignalAt, now)
        XCTAssertNil(record.currentRSSI)
    }

    func testCandidateRetainsExactLatestPacketAndPriorMatch() {
        let payload = Data([0x4C, 0, 0x12, 0x19] + Array(repeating: UInt8(1), count: 25))
        var record = DeviceRecord(id: UUID(), name: nil, at: now)
        record.observe(name: nil, manufacturerData: payload, connectable: false, rssi: -70, at: now)
        record.observe(name: nil, manufacturerData: nil, connectable: nil, rssi: -71, at: now.addingTimeInterval(1))
        XCTAssertTrue(record.isCandidate)
        XCTAssertNil(record.latestManufacturerData)
        XCTAssertEqual(record.latestKind, .missing)
        XCTAssertEqual(record.lastCandidateData, payload)
        XCTAssertEqual(record.displayName, "Unnamed")
    }

    func testDifferentPeripheralIdentifiersRemainSeparate() {
        let a = DeviceRecord(id: UUID(), name: nil, at: now)
        let b = DeviceRecord(id: UUID(), name: nil, at: now)
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: [a, b].map { ($0.id, $0) }).count, 2)
    }
}

final class MeasurementAndExportTests: XCTestCase {
    func testMeasurementUsesOnlyItsTimeBoundsAndValidSamples() {
        let start = Date(timeIntervalSince1970: 100)
        let samples = [(-1.0, -20), (0, -80), (20, -60), (40, 127), (61, -10)].map {
            SignalSample(timestamp: start.addingTimeInterval($0.0), rssi: $0.1)
        }
        let measurement = RoomMeasurement(sessionID: UUID(), candidateID: UUID(), candidateLabel: "Test", spot: "Kitchen",
            startedAt: start, endedAt: start.addingTimeInterval(60), requestedDuration: 60, completion: "Completed", samples: samples)
        XCTAssertEqual(measurement.sampleCount, 2)
        XCTAssertEqual(measurement.medianRSSI, -70)
        XCTAssertEqual(measurement.variation, 10)
    }

    func testEmptyMeasurementHasNoInventedSignal() {
        let measurement = RoomMeasurement(sessionID: UUID(), candidateID: UUID(), candidateLabel: "", spot: "Desk",
            startedAt: Date(), endedAt: Date(), requestedDuration: 60, completion: "Completed", samples: [])
        XCTAssertEqual(measurement.sampleCount, 0)
        XCTAssertNil(measurement.medianRSSI)
        XCTAssertNil(measurement.variation)
    }

    func testCSVEscapesQuotesNewlinesAndSpreadsheetFormulas() {
        XCTAssertEqual(CSVExport.cell("Desk, \"left\"\nside"), "\"Desk, \"\"left\"\"\nside\"")
        XCTAssertEqual(CSVExport.cell("=1+1"), "\"'=1+1\"")
        let id = UUID()
        let row = Observation(sessionID: UUID(), candidateID: id, timestamp: Date(timeIntervalSince1970: 0),
            name: "Unnamed", rawRSSI: -70, manufacturerData: Data([0x4C, 0]), connectable: false)
        let csv = CSVExport.observations([row], labels: [id: "Sofa"])
        XCTAssertTrue(csv.contains(",\"1970-01-01T00:00:00.000Z\","))
        XCTAssertTrue(csv.contains(",-70,"))
        XCTAssertTrue(csv.contains("\"4C 00\""))
        XCTAssertTrue(csv.hasSuffix("\r\n"))
    }

    func testUnavailableRSSIExportsBlank() {
        let row = Observation(sessionID: UUID(), candidateID: UUID(), timestamp: Date(), name: nil,
            rawRSSI: 127, manufacturerData: nil, connectable: nil)
        XCTAssertNil(row.rssi)
        XCTAssertTrue(CSVExport.observations([row], labels: [:]).contains(",,\"No manufacturer data\","))
    }

    func testArchiveRoundTripPreservesIdentifiersAndExactBytes() throws {
        var archive = CaptureArchive()
        let id = UUID()
        var device = DeviceRecord(id: id, name: nil, at: Date())
        device.observe(name: nil, manufacturerData: Data([0x4C, 0, 0x12]), connectable: false, rssi: -65, at: Date())
        archive.devices = [device]
        let result = try JSONDecoder().decode(CaptureArchive.self, from: JSONEncoder().encode(archive))
        XCTAssertEqual(result.sessionID, archive.sessionID)
        XCTAssertEqual(result.devices.first?.id, id)
        XCTAssertEqual(result.devices.first?.latestManufacturerData, Data([0x4C, 0, 0x12]))
    }
}
