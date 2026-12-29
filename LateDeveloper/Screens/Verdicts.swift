/// What the user has said so far about the photos in a suggestion. It is only final once they move on.
struct Verdicts: Equatable {
    let photos: [String]
    /// The one on screen.
    private(set) var current = 0
    private var kept: [String: Bool] = [:]

    /// `keep` is what was kept the last time the photos were looked at.
    init(photos: [String], keep: Set<String> = []) {
        self.photos = photos
        for photo in photos where keep.contains(photo) { kept[photo] = true }
        current = photos.firstIndex { kept[$0] == nil } ?? 0
    }

    var keep: Set<String> { Set(photos.filter { kept[$0] == true }) }
    var binned: Int { photos.count { kept[$0] == false } }
    var undecided: Int { photos.count { kept[$0] == nil } }
    var isDone: Bool { undecided == 0 }

    func isKept(_ photo: String) -> Bool? { kept[photo] }

    mutating func show(_ index: Int) {
        if photos.indices.contains(index) { current = index }
    }

    /// Goes on to the next photo without an answer, round to the start if need be.
    mutating func judge(keep: Bool) {
        kept[photos[current]] = keep
        let next = (1..<max(photos.count, 1)).map { (current + $0) % photos.count }.first { kept[photos[$0]] == nil }
        if let next { current = next }
    }

    /// Its copy couldn't be taken away again.
    mutating func keep(_ photo: String) { kept[photo] = true }

    mutating func keepTheRest() {
        for photo in photos where kept[photo] == nil { kept[photo] = true }
    }

    /// Asks again about the first one that was binned.
    mutating func putOneBack() {
        guard let index = photos.firstIndex(where: { kept[$0] == false }) else { return }
        kept[photos[index]] = nil
        current = index
    }
}
