enum StartupWindowPolicy {
    enum LaunchReason {
        case explicit
        case url
        case login
    }

    enum Window {
        case onboarding
        case settings
    }

    static func window(hasSeenOnboarding: Bool, reason: LaunchReason) -> Window? {
        if !hasSeenOnboarding {
            return .onboarding
        }
        return reason == .explicit ? .settings : nil
    }
}
