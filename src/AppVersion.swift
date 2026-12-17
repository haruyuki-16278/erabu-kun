import Foundation

enum AppVersion {
    static var current: String? {
        current(infoDictionary: Bundle.main.infoDictionary)
    }

    static func current(infoDictionary: [String: Any]?) -> String? {
        guard let version = infoDictionary?["CFBundleShortVersionString"] as? String, !version.isEmpty else {
            return nil
        }
        return version
    }

    static var description: String {
        let version = current ?? NSLocalizedString("Unknown", comment: "")
        return String(format: NSLocalizedString("Current version: %@", comment: ""), version)
    }
}
