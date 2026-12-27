import Foundation
import Rules

// trips look <photos> <work>    looks at the photos and writes work/seen.json and work/small
// trips choose <work>           writes work/index.html, work/key.txt and work/summary.txt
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
        try choose(in: URL(filePath: arguments[1]))
    default:
        throw Failure(description: "Use: trips look <photos> <work>, then trips choose <work>")
    }
} catch {
    print("Failed: \(error)")
    exit(1)
}

func choose(in work: URL) throws {
    let seen = try JSONDecoder().decode([Seen].self, from: Data(contentsOf: work.appending(path: "seen.json")))
    let dated = seen.filter { $0.seconds != nil }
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
            + "scored \(seen.count { $0.score != nil }), screenshots and documents \(seen.count { $0.isScreenshot || $0.isDocument })",
        "", "Photos each month:",
    ]
    let months = Dictionary(grouping: photos) { month($0.taken) }
    summary += months.keys.sorted().map { key in
        let usual = Proposed.usualPlaces(photos, around: months[key]![0].taken.seconds).count
        return "  \(key)  \(months[key]!.count) photos, \(usual) usual place\(usual == 1 ? "" : "s")"
    }
    summary += ["", "Today's rules find:"] + today.map { "  " + line($0, chosen: SeriesFinder.choose($0.photos)?.count ?? 0) }
    summary += ["", "The proposed rules find:"] + proposed.map { "  " + line($0, chosen: Proposed.choose($0.photos).count) }

    // Both choose from the series the proposed rules found, so only the choosing differs.
    var judged: [Judged] = [], key: [String] = []
    for series in proposed {
        let old = numbers(SeriesFinder.choose(series.photos) ?? []), new = numbers(Proposed.choose(series.photos))
        if new.count < 3 && old.isEmpty { continue }
        // The same order every time, so answers still fit after a new run.
        var random = SeededRandom(seed: UInt64(series.photos[0].taken.seconds.magnitude))
        let isOldFirst = random.nextBits() >> 63 == 0
        let title = "\(days(series)), \(series.photos.count) billeder"
        judged.append(Judged(title: title, all: numbers(series.photos), a: isOldFirst ? old : new, b: isOldFirst ? new : old))
        key.append("\(judged.count): A=\(isOldFirst ? "today" : "proposed") B=\(isOldFirst ? "proposed" : "today") \(series.kind)")
    }
    summary += ["", "On the page: \(judged.count) series"]
    try page(judged).write(to: work.appending(path: "index.html"), atomically: true, encoding: .utf8)
    try (key.joined(separator: "\n") + "\n").write(to: work.appending(path: "key.txt"), atomically: true, encoding: .utf8)
    let text = summary.joined(separator: "\n") + "\n"
    try text.write(to: work.appending(path: "summary.txt"), atomically: true, encoding: .utf8)
    print(text)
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
