import Foundation

public enum AdvertisementKind: String, Codable {
    case findMy = "Find My candidate"
    case malformedFindMy = "Find My header, invalid length"
    case otherApple = "Other Apple advertisement"
    case other = "Other advertisement"
    case missing = "No manufacturer data"
}

public enum AdvertisementParser {
    /// CoreBluetooth supplies the company ID and payload, without the outer 1E FF AD header.
    /// Strictly recognizes the standard offline format; this does not identify an owner/model.
    public static func classify(_ data: Data?) -> AdvertisementKind {
        guard let data else { return .missing }
        let bytes = Array(data)
        guard bytes.starts(with: [0x4C, 0x00]) else { return .other }
        if bytes.count >= 3, bytes[2] == 0x12 {
            guard bytes.count == 29, bytes[3] == 0x19 else { return .malformedFindMy }
            return .findMy
        }
        return .otherApple
    }

    public static func hex(_ data: Data?) -> String {
        guard let data else { return "" }
        return data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }
}
