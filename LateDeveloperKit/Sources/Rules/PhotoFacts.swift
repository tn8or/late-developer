import Foundation

/// What the rules know about a photo in the library. Each platform fills this in its own way.
public struct PhotoFacts: Equatable, Sendable {
    public var id: String
    public var taken: Moment
    public var latitude: Double?
    public var longitude: Double?
    /// Where its score sits in this library, from 0 (worst) to 1 (best). See `ranks`.
    public var rank: Double
    /// A 64-bit difference hash of a tiny grey copy. Alike photos have nearly the same bits.
    public var look: UInt64?
    /// The model that took it, if it is known.
    public var camera: String?
    /// How well each face came out, from 0 to 1. Never whose face it is.
    public var faces: [Double]
    public var isScreenshot: Bool
    public var isDocument: Bool
    /// In the buffer, or decided on already.
    public var isUnavailable: Bool
    public var wasInSeries: Bool
    /// Unavailable, but only because it was shown on its own. A trip or an event may still have it. See `Suggestion.mayJoinSeries`.
    public var mayJoinSeries: Bool
    /// False until it has been looked at. Then only its time and place count.
    public var isSeen: Bool

    public init(
        id: String, taken: Moment, latitude: Double? = nil, longitude: Double? = nil, rank: Double = 0.5, look: UInt64? = nil,
        camera: String? = nil, faces: [Double] = [], isScreenshot: Bool = false, isDocument: Bool = false, isUnavailable: Bool = false,
        wasInSeries: Bool = false, mayJoinSeries: Bool = false, isSeen: Bool = true
    ) {
        self.id = id
        self.taken = taken
        self.latitude = latitude
        self.longitude = longitude
        self.rank = rank
        self.look = look
        self.camera = camera
        self.faces = faces
        self.isScreenshot = isScreenshot
        self.isDocument = isDocument
        self.isUnavailable = isUnavailable
        self.wasInSeries = wasInSeries
        self.mayJoinSeries = mayJoinSeries
        self.isSeen = isSeen
    }

    var isPhotograph: Bool { !isScreenshot && !isDocument }
    var hasFaces: Bool { !faces.isEmpty }

    var place: (latitude: Double, longitude: Double)? {
        guard let latitude, let longitude else { return nil }
        return (latitude, longitude)
    }

    func isNearDuplicate(of other: PhotoFacts) -> Bool {
        guard let look, let otherLook = other.look else { return false }
        return abs(taken.seconds - other.taken.seconds) <= 120 && (look ^ otherLook).nonzeroBitCount <= 10
    }

    static func byTime(_ a: PhotoFacts, _ b: PhotoFacts) -> Bool { (a.taken.seconds, a.id) < (b.taken.seconds, b.id) }
    static func byRank(_ a: PhotoFacts, _ b: PhotoFacts) -> Bool { a.rank != b.rank ? a.rank > b.rank : byTime(a, b) }
}

func kilometres(_ a: (latitude: Double, longitude: Double), _ b: (latitude: Double, longitude: Double)) -> Double {
    let rad = Double.pi / 180
    let s = sin((b.latitude - a.latitude) * rad / 2)
    let t = sin((b.longitude - a.longitude) * rad / 2)
    let h = s * s + cos(a.latitude * rad) * cos(b.latitude * rad) * t * t
    return 2 * 6_371 * asin(min(h, 1).squareRoot())
}

/// Scores as ranks from 0 to 1. The platforms score photos differently, so the
/// rules only look at where a photo sits in its own library. Equal scores share a rank.
public func ranks(_ scores: [Double]) -> [Double] {
    if scores.count == 1 { return [0.5] }
    let order = scores.indices.sorted { scores[$0] < scores[$1] }
    var result = [Double](repeating: 0, count: scores.count)
    var start = 0
    while start < order.count {
        var end = start
        while end + 1 < order.count, scores[order[end + 1]] == scores[order[start]] { end += 1 }
        for i in start...end { result[order[i]] = Double(start + end) / 2 / Double(scores.count - 1) }
        start = end + 1
    }
    return result
}
