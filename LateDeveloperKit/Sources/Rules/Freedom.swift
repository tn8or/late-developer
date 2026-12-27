/// How far the app may go with a photo. The user chooses, and each step allows what the ones before it do.
/// The names are stored and shared with Android.
public enum Freedom: String, CaseIterable, Sendable {
    /// Classic developing: light, colour, crop and touches, all worked out from the photo itself.
    case classic
    /// Hold the camera still: may also repair the photo, such as a shaken one, even if a model has to fill in detail.
    case steady
    /// AI balalaika: free generative editing. Nothing is built.
    case wild

    /// Whether the apps can do it yet. A step that isn't ready can be shown, but not chosen.
    public var isReady: Bool { self == .classic }

    /// Faces too. Without this, a face gets the light and colour of the rest of the photo and nothing else.
    public var mayRepair: Bool { self != .classic }

    /// A choice is only worth showing when there is more than one thing to choose.
    public static var isChoice: Bool { allCases.filter(\.isReady).count > 1 }

    /// What a stored choice means in this version. Anything unknown or not ready is classic, never something bolder.
    public static func chosen(_ stored: String?) -> Freedom {
        guard let freedom = stored.flatMap(Freedom.init(rawValue:)), freedom.isReady else { return .classic }
        return freedom
    }
}
