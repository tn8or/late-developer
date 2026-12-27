import Foundation
import Rules

// trips look <photos> <work>    looks at the photos and writes work/seen.json and work/small
// trips choose <work>           writes work/index.html, work/key.txt and work/summary.txt
// trips choose <work> <old index.html> <letters>   compares with the choices preferred on an earlier page, such as BBA
// trips alike <work> <a> <b> ...                   how alike pairs of photos are, by number
let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch (arguments.first, arguments.count) {
    case ("look", 3):
        let work = URL(filePath: arguments[2])
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let seen = try await look(at: URL(filePath: arguments[1]), into: work)
        try JSONEncoder().encode(seen).write(to: work.appending(path: "seen.json"))
        print("Looked at \(seen.count) photos.")
    case ("choose", 2):
        try choose(in: URL(filePath: arguments[1]), earlier: [])
    case ("choose", 4):
        try choose(in: URL(filePath: arguments[1]), earlier: preferred(on: URL(filePath: arguments[2]), letters: arguments[3]))
    case ("alike", 4...):
        let photos = try JSONDecoder().decode([Seen].self, from: Data(contentsOf: URL(filePath: arguments[1]).appending(path: "seen.json")))
        guard let likeness = Likeness(photos) else { throw Failure(description: "No descriptions. Run trips look again.") }
        print("Alike below \(likeness.limit)")
        for index in stride(from: 2, to: arguments.count - 1, by: 2) {
            let (a, b) = (arguments[index], arguments[index + 1])
            print("\(a) \(b): \(likeness.distance(a, b).map { "\($0)" } ?? "unknown")")
        }
    default:
        throw Failure(description: "Use: trips look <photos> <work>, then trips choose <work>")
    }
} catch {
    print("Failed: \(error)")
    exit(1)
}

/// The choice preferred for each series on an earlier page.
func preferred(on page: URL, letters: String) throws -> [(all: Set<Int>, chosen: [Int])] {
    let start = "const series = ", end = ", key = "
    guard let line = try String(contentsOf: page, encoding: .utf8).split(separator: "\n").first(where: { $0.contains(start) }),
          let from = line.range(of: start), let to = line.range(of: end) else { throw Failure(description: "Can't read \(page.path)") }
    let series = try JSONDecoder().decode([Judged].self, from: Data(line[from.upperBound..<to.lowerBound].utf8))
    guard series.count == letters.count, letters.allSatisfy({ "AB".contains($0) }) else {
        throw Failure(description: "The page has \(series.count) series, so it takes that many letters, A or B.")
    }
    return zip(series, letters).map { (Set($0.all), $1 == "A" ? $0.a : $0.b) }
}

func choose(in work: URL, earlier: [(all: Set<Int>, chosen: [Int])]) throws {
    let seen = try JSONDecoder().decode([Seen].self, from: Data(contentsOf: work.appending(path: "seen.json")))
    let dated = withZones(seen).filter { $0.seconds != nil }
    let likeness = Likeness(seen)
    let faces = Dictionary(uniqueKeysWithValues: seen.compactMap { photo in photo.faces.map { (String(photo.number), $0) } })
    let places = ranks(dated.map { $0.score ?? 0 })
    let photos = zip(dated, places).map { photo, rank in
        PhotoFacts(
            id: String(photo.number), taken: Moment(seconds: photo.seconds!, offset: photo.offset),
            latitude: photo.latitude, longitude: photo.longitude, rank: rank, look: photo.look,
            isScreenshot: photo.isScreenshot, isDocument: photo.isDocument
        )
    }
    let now = Moment(seconds: Int64(Date.now.timeIntervalSince1970), offset: TimeZone.current.secondsFromGMT())
    let today = SeriesFinder.find(photos, now: now).filter { $0.kind != .earlierYear }
        .map { Series(kind: $0.kind, photos: $0.photos) }
    let proposed = Proposed.find(photos)

    // The summary may be passed on, so it says nothing about where.
    var summary = [
        "Photos: \(seen.count), with a time \(dated.count), with a place \(dated.count { $0.latitude != nil }), "
            + "scored \(seen.count { $0.score != nil }), screenshots and documents \(seen.count { $0.isScreenshot || $0.isDocument }), with faces \(faces.values.count { !$0.isEmpty })",
        "", "Photos each month:",
    ]
    let months = Dictionary(grouping: photos) { month($0.taken) }
    summary += months.keys.sorted().map { key in
        let usual = Proposed.usualPlaces(photos, around: months[key]![0].taken.seconds).count
        return "  \(key)  \(months[key]!.count) photos, \(usual) usual place\(usual == 1 ? "" : "s")"
    }
    summary += ["", "Today's rules find:"] + today.map { "  " + line($0, chosen: SeriesFinder.choose($0.photos)?.count ?? 0) }
    summary += ["", "The proposed rules find:"] + proposed.map { "  " + line($0, chosen: Proposed.choose($0.photos, likeness: likeness, faces: faces).count) }

    // Both choose from the series the proposed rules found, so only the choosing differs.
    let oldName = earlier.isEmpty ? "today" : "preferred before"
    var judged: [Judged] = [], key: [String] = []
    for series in proposed {
        let all = Set(numbers(series.photos)), new = numbers(Proposed.choose(series.photos, likeness: likeness, faces: faces))
        let before = earlier.max { $0.all.intersection(all).count < $1.all.intersection(all).count }
        let old = before?.chosen ?? numbers(SeriesFinder.choose(series.photos) ?? [])
        if new.count < 3 && old.isEmpty || !earlier.isEmpty && (Set(old) == Set(new) || before!.all.isDisjoint(with: all)) { continue }
        // The same order every time, so answers still fit after a new run.
        var random = SeededRandom(seed: UInt64(series.photos[0].taken.seconds.magnitude))
        let isOldFirst = random.nextIndex(2) == 0
        let title = "\(days(series)), \(series.photos.count) billeder"
        judged.append(Judged(title: title, all: numbers(series.photos), a: isOldFirst ? old : new, b: isOldFirst ? new : old))
        key.append("\(judged.count): A=\(isOldFirst ? oldName : "proposed") B=\(isOldFirst ? "proposed" : oldName) \(series.kind)")
    }
    summary += ["", "On the page: \(judged.count) series"]
    try page(judged).write(to: work.appending(path: "index.html"), atomically: true, encoding: .utf8)
    try (key.joined(separator: "\n") + "\n").write(to: work.appending(path: "key.txt"), atomically: true, encoding: .utf8)
    let text = summary.joined(separator: "\n") + "\n"
    try text.write(to: work.appending(path: "summary.txt"), atomically: true, encoding: .utf8)
    print(text)
}

/// A camera and an edited copy of its photo can disagree on the zone, although the clock shows the same.
/// A photo that doesn't say gets the zone of one from the same second on the clock.
func withZones(_ seen: [Seen]) -> [Seen] {
    var zones: [Int64: Int] = [:]
    for photo in seen where photo.hasZone == true { if let seconds = photo.seconds { zones[seconds + Int64(photo.offset)] = photo.offset } }
    return seen.map { photo in
        guard photo.hasZone == false, let seconds = photo.seconds, let offset = zones[seconds + Int64(photo.offset)] else { return photo }
        var photo = photo
        photo.seconds = seconds + Int64(photo.offset - offset)
        photo.offset = offset
        return photo
    }
}

func numbers(_ photos: [PhotoFacts]) -> [Int] { photos.map { Int($0.id)! } }

func month(_ time: Moment) -> String { "\(time.date.year)-\(time.date.month < 10 ? "0" : "")\(time.date.month)" }

func days(_ series: Series) -> String {
    let first = series.photos.first!.taken.date, last = series.photos.last!.taken.date
    let end = "\(last.day)/\(last.month) \(last.year)"
    return first == last ? end : "\(first.day)/\(first.month)\(first.year == last.year ? "" : " \(first.year)") til \(end)"
}

func line(_ series: Series, chosen: Int) -> String {
    let length = series.photos.last!.taken.day - series.photos.first!.taken.day + 1
    return "\(series.kind) \(month(series.photos[0].taken)), \(length) day\(length == 1 ? "" : "s"), \(series.photos.count) photos, "
        + "\(Proposed.moments(series.photos)) moments, chooses \(chosen)"
}
