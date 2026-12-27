/// Live Photos and Motion Photos hold a short video. When the photo is shaken, one of its frames can be the better picture.
/// Nothing is guessed, but a frame has fewer pixels and shows another moment.
public enum Sharper {
    public struct Frame: Equatable, Sendable {
        /// Seconds from the photo, below zero before it.
        public var fromPhoto: Double
        /// See `Shaken`.
        public var shaken: Double
        /// A difference hash, as in `PhotoFacts`.
        public var look: UInt64?
        public var faces: Int

        public init(fromPhoto: Double, shaken: Double, look: UInt64?, faces: Int) {
            self.fromPhoto = fromPhoto
            self.shaken = shaken
            self.look = look
            self.faces = faces
        }
    }

    /// How much better a frame has to be. The photo has more pixels, and is the moment that was chosen.
    private static let photoIsWorth = 1.4
    /// With more bits apart, the phone was on its way up or down.
    private static let mostBitsApart = 20

    /// Whether it is worth opening the video. No frame can beat a photo that is sharper than this.
    public static func isWorthSeeking(shaken: Double) -> Bool { photoIsWorth * (1 - shaken) < 1 }

    /// The place in `frames` of the one to use, or nil to stay with the photo. Nobody in the photo may be missing from it.
    public static func choose(insteadOf photo: Frame, among frames: [Frame]) -> Int? {
        var best: Int?
        var most = photoIsWorth * (1 - photo.shaken)
        for (place, frame) in frames.enumerated() {
            guard let look = frame.look, let photoLook = photo.look, (look ^ photoLook).nonzeroBitCount <= mostBitsApart,
                  // A frame that would need a better one itself is no better picture.
                  frame.faces >= photo.faces, !isWorthSeeking(shaken: frame.shaken) else { continue }
            let worth = (1 - frame.shaken) * (1 - abs(frame.fromPhoto) / 10)
            if worth > most { (best, most) = (place, worth) }
        }
        return best
    }
}
