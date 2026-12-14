import Foundation

public enum CSVExport {
    public static func cell(_ value: String) -> String {
        // Quoting alone does not prevent spreadsheet formula execution from a BLE name/room label.
        let stripped = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = stripped.first.map { "=+-@".contains($0) } == true ? "'" + value : value
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    public static func number(_ value: Double?) -> String {
        value.map { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? ""
    }

    public static func observations(_ rows: [Observation], labels: [UUID: String]) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let header = "session_id,peripheral_id,label,timestamp_utc,advertised_name,rssi_dbm,classification,connectable,manufacturer_hex"
        var lines = [header]
        for row in rows {
            var fields: [String] = [cell(row.sessionID.uuidString), cell(row.candidateID.uuidString)]
            fields.append(cell(labels[row.candidateID] ?? ""))
            fields.append(cell(formatter.string(from: row.timestamp)))
            fields.append(cell(row.name ?? ""))
            fields.append(row.rssi.map { String($0) } ?? "")
            fields.append(cell(row.kind.rawValue))
            fields.append(cell(row.connectable.map { $0 ? "true" : "false" } ?? ""))
            fields.append(cell(AdvertisementParser.hex(row.manufacturerData)))
            lines.append(fields.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    public static func measurements(_ rows: [RoomMeasurement]) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let header = "measurement_id,session_id,peripheral_id,label,room_or_spot,started_utc,ended_utc,requested_seconds,actual_seconds,status,sample_count,median_rssi_dbm,variation_stddev_db"
        return ([header] + rows.map { row in
            let text = [row.id.uuidString, row.sessionID.uuidString, row.candidateID.uuidString, row.candidateLabel, row.spot,
                        formatter.string(from: row.startedAt), formatter.string(from: row.endedAt)].map(cell)
            let values = [number(row.requestedDuration), number(row.endedAt.timeIntervalSince(row.startedAt)), cell(row.completion),
                          String(row.sampleCount), number(row.medianRSSI), number(row.variation)]
            return (text + values).joined(separator: ",")
        }).joined(separator: "\r\n") + "\r\n"
    }
}
