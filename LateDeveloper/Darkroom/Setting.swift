import Foundation

/// The settings he asks about once, until the user has decided. In the order he asks, and a new one is asked about by itself.
enum Setting: String, CaseIterable, Sendable {
    /// Editing the original instead of saving a copy.
    case original
    /// Getting to know people and animals.
    case people
    /// A sharper moment from the video of a shaken photo.
    case moment
    /// Opening the app when the user logs in to the Mac.
    case login
    /// The anonymous statistics.
    case statistics
    /// Fetching photos from iCloud on mobile data too.
    case mobileData

    private static let key = "settledSettings", askedKey = "askedAboutSettings"

    /// Whether the user has answered. What was chosen is kept with each setting.
    func isSettled(in defaults: UserDefaults) -> Bool { defaults.stringArray(forKey: Self.key)?.contains(rawValue) == true }

    func settle(in defaults: UserDefaults) {
        guard !isSettled(in: defaults) else { return }
        defaults.set((defaults.stringArray(forKey: Self.key) ?? []) + [rawValue], forKey: Self.key)
    }

    /// Whether he has begun to ask on the day that began at `day`.
    static func hasAsked(_ day: Date, in defaults: UserDefaults) -> Bool { defaults.object(forKey: askedKey) as? Date == day }
    static func setAsked(_ day: Date, in defaults: UserDefaults) { defaults.set(day, forKey: askedKey) }
}
