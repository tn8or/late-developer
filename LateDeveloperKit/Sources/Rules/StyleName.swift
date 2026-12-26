/// Muted comes first: it wins when nothing else is clearly better.
public enum StyleName: String, CaseIterable, Sendable {
    case muted, warm, cool, mono

    public var style: Style {
        switch self {
        case .muted: Style(name: rawValue, curve: [0.02, 0.25, 0.5, 0.74, 0.97], saturation: 0.85, warmth: 0)
        case .warm: Style(name: rawValue, curve: [0.03, 0.26, 0.51, 0.75, 0.97], saturation: 0.9, warmth: 0.03)
        case .cool: Style(name: rawValue, curve: [0.02, 0.24, 0.49, 0.74, 0.97], saturation: 0.85, warmth: -0.025)
        case .mono: Style(name: rawValue, curve: [0.01, 0.22, 0.5, 0.78, 0.98], saturation: 0, warmth: 0)
        }
    }

    private func score(_ m: Measured, hasFaces: Bool) -> Double {
        switch self {
        case .muted: 0.5
        case .warm: 0.35 + min(max(1.5 * (m.red - m.blue), 0), 0.3)
        case .cool: 0.35 + min(max(1.5 * (m.blue - m.red), 0), 0.3) - (hasFaces ? 0.2 : 0)
        case .mono: 0.35 + (m.saturation < 0.12 ? 0.3 : 0) + (m.p95 - m.p5 > 0.6 ? 0.1 : 0)
        }
    }

    /// One style for all the photos, which is one photo or a whole series.
    public static func choose(_ photos: [Measured], hasFaces: Bool, taste: Taste) -> StyleName {
        let m = Measured.average(photos)
        let scores = allCases.map { $0.score(m, hasFaces: hasFaces) + taste["style.\($0.rawValue)"] / 2 }
        return allCases[scores.firstIndex(of: scores.max()!)!]
    }
}
