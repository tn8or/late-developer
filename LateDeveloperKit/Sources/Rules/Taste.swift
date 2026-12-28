/// What the user tends to keep: a weight from -0.3 to 0.3 per key, such as "style.warm" or "kind.series".
public struct Taste: Equatable, Sendable {
    public private(set) var weights: [String: Double]

    private static let limit = 0.3
    private static let step = 0.25

    public init(weights: [String: Double] = [:]) { self.weights = weights }

    subscript(key: String) -> Double { min(max(weights[key] ?? 0, -Self.limit), Self.limit) }

    /// Each decision moves the weight a quarter of the way to its limit.
    public func after(_ key: String, kept: Bool) -> Taste {
        var next = self
        next.weights[key] = self[key] + Self.step * ((kept ? Self.limit : -Self.limit) - self[key])
        return next
    }

    /// What a decision says something about. If the user did the picking, that is only the style.
    public static func keys(_ kind: Suggestion.Kind, style: String?, reason: String?) -> [String] {
        let style = style.map { ["style.\($0)"] } ?? []
        if kind == .asked { return style }
        return [kind.isSeries ? "kind.series" : "kind.single"] + style + (reason.map { ["reason.\($0)"] } ?? [])
    }

    /// One answer for each style in a suggestion, however many photos have it. Otherwise one long series would decide everything after it.
    /// The user likes a style if they kept at least half of the photos that have it.
    public static func answers(_ photos: [(style: String, kept: Bool)]) -> [(style: String, kept: Bool)] {
        var styles: [String] = []
        for photo in photos where !styles.contains(photo.style) { styles.append(photo.style) }
        return styles.map { style in
            let those = photos.filter { $0.style == style }
            return (style, those.count(where: \.kept) * 2 >= those.count)
        }
    }

    /// How often something is chosen, from its starting share.
    func share(_ key: String, base: Double) -> Double { base * (1 + 2 * self[key]) }
}
