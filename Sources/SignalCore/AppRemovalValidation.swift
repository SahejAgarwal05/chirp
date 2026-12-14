import Foundation

public enum AppRemovalValidation {
    public enum ValidationError: LocalizedError {
        case notApplication, differentCopy, wrongIdentifier

        public var errorDescription: String? {
            switch self {
            case .notApplication: return "Select the built iPhone Signal Finder.app, not a project folder or executable."
            case .differentCopy: return "Select the same copy of iPhone Signal Finder that is currently running."
            case .wrongIdentifier: return "The selected application is not iPhone Signal Finder."
            }
        }
    }

    /// A matching bundle ID alone must never authorize removing a different copy or directory.
    public static func verify(selected: URL, running: URL, selectedBundleID: String?) throws -> URL {
        guard selected.isFileURL, running.isFileURL,
              selected.pathExtension.lowercased() == "app", running.pathExtension.lowercased() == "app" else {
            throw ValidationError.notApplication
        }
        let selected = selected.standardizedFileURL.resolvingSymlinksInPath()
        let running = running.standardizedFileURL.resolvingSymlinksInPath()
        guard selected == running else { throw ValidationError.differentCopy }
        guard selectedBundleID == "com.local.iphonesignalfinder" else { throw ValidationError.wrongIdentifier }
        return selected
    }
}
