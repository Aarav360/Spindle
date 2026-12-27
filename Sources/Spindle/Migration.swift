import Foundation

/// The app used to be called Turntable, under another bundle ID, so macOS treats Spindle as a
/// different app. On first launch this copies the old settings (scene, lyrics, music app, card
/// pile and so on) across once. The old ones are left where they are.
enum Migration {
    private static let oldDomain = "local.vinylformac.Turntable"
    private static let done = "copiedTurntableSettings"

    static func copyTurntableSettings(into defaults: UserDefaults = .standard) {
        // Only the built app: a plain `swift run` has its own throwaway domain.
        guard Bundle.main.bundleIdentifier == "io.github.aarav360.Spindle", !defaults.bool(forKey: done) else { return }
        let old = defaults.persistentDomain(forName: oldDomain) ?? [:]
        for (key, value) in old where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        defaults.set(true, forKey: done)
        log.notice("copied \(old.count, privacy: .public) settings from Turntable")
    }
}
