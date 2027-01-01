/// Muted comes first: it wins when nothing else is clearly better. Vivid is for photos that have colour to bring out.
/// Every curve starts in black: one that starts above it gives strong colours to what is nearly black.
/// White stays white or very nearly, so skies and snow don't turn grey, and dark skin isn't made darker.
public enum StyleName: String, CaseIterable, Sendable {
    case muted, vivid, warm, cool, mono

    public var style: Style {
        switch self {
        case .muted: Style(name: rawValue, curve: [0, 0.225, 0.515, 0.778, 1], saturation: 0.95, warmth: 0)
        case .vivid: Style(name: rawValue, curve: [0, 0.205, 0.522, 0.805, 1], saturation: 1.42, warmth: 0)
        case .warm: Style(name: rawValue, curve: [0, 0.225, 0.525, 0.79, 1], saturation: 1.25, warmth: 0.02)
        case .cool: Style(name: rawValue, curve: [0, 0.22, 0.512, 0.785, 1], saturation: 1.25, warmth: -0.02)
        case .mono: Style(name: rawValue, curve: [0, 0.19, 0.5, 0.795, 1], saturation: 0, warmth: 0)
        }
    }

    private func score(_ m: Measured, hasFaces: Bool) -> Double {
        switch self {
        case .muted: 0.5
        // Strong colours are strong enough. Gentler on skin: with faces, only if you have kept enough vivid photos.
        case .vivid: 0.3 + 0.8 * min(m.saturation, 0.33) - max(m.saturation - 0.6, 0) - (hasFaces ? 0.1 : 0)
        case .warm: 0.33 + min(max(m.red - m.blue, 0), 0.3)
        case .cool: 0.33 + min(max(m.blue - m.red, 0), 0.3) - (hasFaces ? 0.2 : 0)
        case .mono: 0.35 + (Self.isGrey(m) ? 0.3 : 0) + (m.p95 - m.p5 > 0.6 ? 0.1 : 0)
        }
    }

    private static func isGrey(_ m: Measured) -> Bool { m.saturation < 0.03 }

    /// A style for each photo in a series. They share one, so they belong together. A whole series in black and white gets monotonous,
    /// so where that would win, only the quarter that suits it best gets it. Unless there is no colour in the photos to begin with.
    /// `colour` is what the series has already, if some of it was developed before.
    public static func chooseSeries(_ photos: [Measured], hasFaces: Bool, taste: Taste, colour: StyleName? = nil) -> [StyleName] {
        let isMono = choose(photos, hasFaces: hasFaces, taste: taste) == .mono
        if isMono, isGrey(.average(photos)) { return photos.map { _ in .mono } }
        let shared = colour ?? best(allCases.filter { $0 != .mono }, photos, hasFaces, taste)
        guard isMono else { return photos.map { _ in shared } }
        let suited = photos.indices.sorted { a, b in
            let (x, y) = (photos[a], photos[b])
            if isGrey(x) != isGrey(y) { return isGrey(x) }
            return (x.p95 - x.p5, -a) > (y.p95 - y.p5, -b)
        }.prefix(max(photos.count / 4, 1))
        return photos.indices.map { suited.contains($0) ? .mono : shared }
    }

    /// One style for all the photos together.
    public static func choose(_ photos: [Measured], hasFaces: Bool, taste: Taste) -> StyleName {
        best(allCases, photos, hasFaces, taste)
    }

    private static func best(_ styles: [StyleName], _ photos: [Measured], _ hasFaces: Bool, _ taste: Taste) -> StyleName {
        let m = Measured.average(photos)
        let scores = styles.map { $0.score(m, hasFaces: hasFaces) + taste["style.\($0.rawValue)"] / 2 }
        return styles[scores.firstIndex(of: scores.max()!)!]
    }
}

extension Style {
    /// Leaves every colour as it is, for drawing only the crop and the bend of a recipe.
    public static let none = Style(name: "none", curve: [0, 0.25, 0.5, 0.75, 1], saturation: 1, warmth: 0)
}
