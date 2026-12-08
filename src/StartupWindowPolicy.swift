enum StartupWindowPolicy {
    enum Window {
        case onboarding
        case settings
    }

    static func window(hasSeenOnboarding: Bool) -> Window {
        hasSeenOnboarding ? .settings : .onboarding
    }
}
