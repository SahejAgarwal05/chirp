import Foundation

// Minimal XCTest-compatible assertion harness for Macs with Command Line Tools only.
class XCTestCase {}
private var failureCount = 0
private var assertionCount = 0

private func check(_ passed: Bool, _ message: String, file: StaticString, line: UInt) {
    assertionCount += 1
    if !passed {
        failureCount += 1
        print("FAIL \(file):\(line): \(message)")
    }
}

func XCTAssertEqual<T: Equatable>(_ lhs: T, _ rhs: T, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    check(lhs == rhs, "Expected \(lhs) == \(rhs). \(message)", file: file, line: line)
}
func XCTAssertNotEqual<T: Equatable>(_ lhs: T, _ rhs: T, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    check(lhs != rhs, "Expected different values. \(message)", file: file, line: line)
}
func XCTAssertTrue(_ value: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    check(value, "Expected true. \(message)", file: file, line: line)
}
func XCTAssertFalse(_ value: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    check(!value, "Expected false. \(message)", file: file, line: line)
}
func XCTAssertNil<T>(_ value: T?, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    check(value == nil, "Expected nil. \(message)", file: file, line: line)
}

@main
struct CoreChecks {
    static func main() {
        let parser = AdvertisementParserTests()
        let removal = AppRemovalValidationTests()
        let signal = SignalAnalysisTests()
        let data = MeasurementAndExportTests()
        let tests: [(String, () throws -> Void)] = [
            ("uninstall accepts the running app only", removal.testAcceptsOnlyTheRunningAppWithItsExpectedIdentifier),
            ("uninstall rejects other apps, folders and IDs", removal.testRejectsOtherCopiesFoldersExecutablesAndBundleIDs),
            ("valid standard advertisement", parser.testValidStandardOfflineAdvertisement),
            ("every truncated payload", parser.testEveryTruncatedLengthIsRejectedWithoutCrashing),
            ("extra bytes and wrong length marker", parser.testExtraBytesAndWrongLengthMarkerAreRejected),
            ("unrelated and missing data", parser.testUnrelatedAppleNonAppleAndMissingData),
            ("outer header rejection", parser.testOuterHeaderIsNotAcceptedOrStripped),
            ("exact hex and Data slices", parser.testHexPreservesExactBytesAndSlices),
            ("odd/even rolling median and outliers", signal.testMedianOddEvenAndOutlier),
            ("rolling time window and unavailable RSSI", signal.testTimeWindowRejectsExpiredFutureAndUnavailableSamples),
            ("trend count, coverage and freshness", signal.testTrendRequiresCoverageCountFreshnessAndBothHalves),
            ("steady trend and variation", signal.testSteadyTrendAndVariation),
            ("127 excluded from history and count", signal.testUnavailableRSSIDoesNotEnterHistoryOrSampleCount),
            ("latest raw bytes and prior candidate match", signal.testCandidateRetainsExactLatestPacketAndPriorMatch),
            ("separate peripheral identifiers", signal.testDifferentPeripheralIdentifiersRemainSeparate),
            ("measurement time bounds", data.testMeasurementUsesOnlyItsTimeBoundsAndValidSamples),
            ("empty measurement", data.testEmptyMeasurementHasNoInventedSignal),
            ("CSV escaping and numeric RSSI", data.testCSVEscapesQuotesNewlinesAndSpreadsheetFormulas),
            ("unavailable RSSI exports blank", data.testUnavailableRSSIExportsBlank),
            ("archive round trip", data.testArchiveRoundTripPreservesIdentifiersAndExactBytes)
        ]
        for (name, test) in tests {
            let before = failureCount
            do { try test() }
            catch { failureCount += 1; print("FAIL \(name): \(error)") }
            print("\(failureCount == before ? "PASS" : "FAIL") \(name)")
        }
        print("\(tests.count) cases, \(assertionCount) assertions, \(failureCount) failures. Synthetic data only; no Bluetooth hardware exercised.")
        if failureCount > 0 { exit(1) }
    }
}
