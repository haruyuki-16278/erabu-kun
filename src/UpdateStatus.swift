import SwiftUI

final class UpdateStatus: ObservableObject {
    static let shared = UpdateStatus()

    @Published private(set) var availableVersion: String?

    func check() {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else { return }
        UpdateChecker.check(currentVersion: version) { [weak self] version in
            DispatchQueue.main.async {
                self?.availableVersion = version
            }
        }
    }
}
