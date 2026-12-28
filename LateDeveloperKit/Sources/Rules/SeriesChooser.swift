import Foundation

/// Which photos of a series stay. Every photo has to get over a bar that rises with what is already chosen, so there is no fixed number.
struct SeriesChooser {
    /// How much the bar rises as the choice grows.
    private static let rise = 0.08
    /// From this many on it rises faster, so a trip with a thousand photos is still something to look through.
    private static let plenty = 30
    private static let steepRise = 0.01
    /// What a photo loses if it was taken at the same time as one already chosen, or shows the same thing.
    private static let sameMoment = 0.35
    private static let sameThing = 0.35
    /// What it gains in a part of the series, one of six, that has nothing yet, and by showing people when the choice has too few.
    private static let newPart = 0.25
    private static let parts = 6.0
    private static let morePeople = 0.15
    /// Posed again, or one of a burst: within this time and nearly the same picture.
    private static let nearSeconds: Int64 = 60
    private static let nearlySame = 0.7
    /// The same without anything to tell how alike the pictures are.
    private static let sameShotSeconds: Int64 = 15
    /// A night or a quiet day counts as no more than this.
    private static let longPause: Int64 = 2 * hour

    private let photos: [PhotoFacts]
    private let likeness: PictureLikeness?
    private let times: [Double]
    private let part: Double
    private let worths: [Double]

    init(_ photos: [PhotoFacts], likeness: PictureLikeness?) {
        let photos = photos.sorted(by: PhotoFacts.byTime)
        self.photos = photos
        self.likeness = likeness
        var times = [0.0]
        for (a, b) in zip(photos, photos.dropFirst()) {
            times.append(times.last! + Double(min(b.taken.seconds - a.taken.seconds, Self.longPause)))
        }
        self.times = times
        part = max(times.last! / Self.parts, Double(Proposals.momentMinutes * 60))
        worths = Self.worths(photos)
    }

    func choose() -> [PhotoFacts] {
        if photos.isEmpty { return [] }
        let chosen = withEveryDay(best())
        var result: [PhotoFacts] = []
        for index in chosen.sorted() {
            let others = Set(chosen.map { photos[$0].id }).union(result.map(\.id))
            result.append(bestFaces(photos[index], butNot: others))
        }
        return result.sorted(by: PhotoFacts.byTime)
    }

    /// The best one first, and then always the one that adds most.
    private func best() -> [Int] {
        let people = share(photos.indices)
        var left = Array(photos.indices)
        var chosen: [Int] = []
        // How much each photo is like the chosen one it is most like, and how far it is from the nearest.
        var seen = [Double](repeating: 0, count: photos.count)
        var far = [Double](repeating: .infinity, count: photos.count)
        while !left.isEmpty {
            let needsPeople = !chosen.isEmpty && share(chosen) < people
            let bar = Self.rise * log(1 + Double(chosen.count)) + Self.steepRise * Double(max(chosen.count - Self.plenty, 0))
            let values = left.map { index in
                if chosen.isEmpty { return worths[index] }
                return worths[index] - seen[index] + Self.newPart * min(far[index] / part, 1)
                    + (needsPeople && photos[index].hasFaces ? Self.morePeople : 0) - bar
            }
            let most = values.max()!
            let at = values.firstIndex(of: most)!
            // A small series still gets its few photos, if they are fair.
            if most < Proposals.seriesBar, chosen.count >= Proposals.seriesMin || photos[left[at]].rank < Proposals.seriesFair { break }
            let new = left.remove(at: at)
            chosen.append(new)
            left.removeAll { isSameShot(photos[new], photos[$0]) }
            for index in left {
                seen[index] = max(seen[index], sameness(photos[new], photos[index]))
                far[index] = min(far[index], abs(times[new] - times[index]))
            }
        }
        return chosen
    }

    private func share(_ indices: some Collection<Int>) -> Double {
        Double(indices.count { photos[$0].hasFaces }) / Double(indices.count)
    }

    /// Every day gets its best photo, if it is fair, also when the other days are far better.
    private func withEveryDay(_ chosen: [Int]) -> [Int] {
        var chosen = chosen
        for (_, day) in Dictionary(grouping: photos.indices, by: { photos[$0].taken.day }).sorted(by: { $0.key < $1.key }) {
            if chosen.contains(where: day.contains) { continue }
            let new = day.filter { index in
                photos[index].rank >= Proposals.seriesFair && !chosen.contains { isSameShot(photos[$0], photos[index]) }
            }
            if let best = new.max(by: { worths[$0] < worths[$1] }) { chosen.append(best) }
        }
        return chosen
    }

    /// Of the same people posed again, the one where the faces came out clearly best.
    private func bestFaces(_ photo: PhotoFacts, butNot others: Set<String>) -> PhotoFacts {
        guard photo.hasFaces, let likeness else { return photo }
        let again = photos.filter { other in
            abs(other.taken.seconds - photo.taken.seconds) <= Self.sameShotSeconds && other.faces.count == photo.faces.count
                && other.rank >= photo.rank - 0.2 && !others.contains(other.id)
                && (likeness.between(other, photo) ?? 0) >= Self.nearlySame
        }
        func quality(_ photo: PhotoFacts) -> Double { photo.faces.reduce(0, +) / Double(photo.faces.count) }
        guard let best = again.max(by: { quality($0) < quality($1) }), quality(best) > quality(photo) + 0.05 else { return photo }
        return best
    }

    /// How good a photo is in the whole library, in its series and among those taken within an hour, in equal parts.
    /// Without the last one, a bright morning would leave nothing for a dark evening.
    private static func worths(_ photos: [PhotoFacts]) -> [Double] {
        let own = ranks(photos.map(\.rank))
        var from = 0, to = 0
        return photos.indices.map { index in
            let photo = photos[index]
            while photo.taken.seconds - photos[from].taken.seconds > hour { from += 1 }
            while to < photos.count, photos[to].taken.seconds - photo.taken.seconds <= hour { to += 1 }
            let others = Double(to - from - 1)
            // Best of two or three says little, so then the series counts instead.
            let trust = min(others / 5, 1)
            let local = others > 0 ? Double(photos[from..<to].count { $0.rank < photo.rank }) / others : 0
            return (photo.rank + own[index] + trust * local + (1 - trust) * own[index]) / 3
        }
    }

    /// Posed again, one of a burst, an edited copy, or the same thing from the same angle at another time.
    private func isSameShot(_ a: PhotoFacts, _ b: PhotoFacts) -> Bool {
        let apart = abs(a.taken.seconds - b.taken.seconds)
        if let alike = likeness?.between(a, b) { return alike == 1 || apart <= Self.nearSeconds && alike >= Self.nearlySame }
        return apart <= Self.sameShotSeconds || a.isNearDuplicate(of: b)
    }

    private func sameness(_ a: PhotoFacts, _ b: PhotoFacts) -> Double {
        let apart = Double(abs(a.taken.seconds - b.taken.seconds)) / Double(Proposals.momentMinutes * 60)
        return max(Self.sameMoment * max(0, 1 - apart), Self.sameThing * (likeness?.between(a, b) ?? 0))
    }
}

extension SeriesFinder {
    /// The photos of a series that are worth keeping, in the order they were taken, or nil if fewer than three are fair.
    /// On its own scale even the worst trip has a best photo, so this looks at the whole library's.
    /// Also nil if the user has seen every one of them on its own already.
    public static func choose(_ photos: [PhotoFacts], likeness: PictureLikeness? = nil) -> [PhotoFacts]? {
        let chosen = SeriesChooser(photos, likeness: likeness).choose()
        if chosen.allSatisfy(\.isUnavailable) { return nil }
        return chosen.count { $0.rank >= Proposals.seriesFair } >= Proposals.seriesMin ? chosen : nil
    }
}
