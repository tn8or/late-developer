/// How far the app may go with a photo. The user chooses, and each step allows what the ones before it do.
/// The names are stored and shared with Android.
public enum Freedom: String, CaseIterable, Sendable {
    /// Light, colour, crop and touches, all worked out from the photo itself.
    case natural
    /// May also repair the photo, such as a shaken one, even if a model has to fill in detail.
    case steady
    /// Free generative editing. Nothing is built.
    case wild

    /// Whether the apps can do it yet. A step that isn't ready can be shown, but not chosen.
    public var isReady: Bool { self == .natural }

    public var mayRepair: Bool { self != .natural }

    /// Faces get the light and colour of the rest of the photo and nothing else. A repair has to leave them as they are.
    public var mayRepairFaces: Bool { false }

    /// A choice is only worth showing when there is more than one thing to choose.
    public static var isChoice: Bool { allCases.filter(\.isReady).count > 1 }

    /// What a stored choice means in this version. Anything unknown or not ready is natural, never something bolder.
    public static func chosen(_ stored: String?) -> Freedom {
        guard let freedom = stored.flatMap(Freedom.init(rawValue:)), freedom.isReady else { return .natural }
        return freedom
    }
}
