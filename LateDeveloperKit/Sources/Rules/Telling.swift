public enum Notifier {
    /// When to notify, in seconds since 1970: now or later, or nil when there is nothing to show.
    public static func time(now: Moment, lastNotified: Int64?, hasSomethingReady: Bool) -> Int64? {
        if !hasSomethingReady { return nil }
        let hourNow = Int(now.secondOfDay / hour)
        let toldToday = lastNotified.map { Moment(seconds: $0, offset: now.offset).day >= now.day } ?? false
        let morning = now.seconds - now.secondOfDay + Int64(Proposals.quietToHour) * hour
        if toldToday || hourNow >= Proposals.quietFromHour { return morning + day }
        return hourNow < Proposals.quietToHour ? morning : now.seconds
    }
}

public enum Language: Sendable { case english, danish }

/// The app's voice: short and a little dry, in British English or Danish. Built from what is known, so it is always true.
/// The Danish is written to sound right in Danish, not to match word for word.
public enum Caption {
    /// `people` are those the user has named, from `Acquaintances.company`. A missing fact is left out.
    public static func found(
        _ kind: Suggestion.Kind, taken: Moment, now: Moment, count: Int, place: String? = nil, people: [String] = [], in language: Language = .english
    ) -> String {
        let time = time(taken, now: now, in: language)
        let year = taken.date.year
        let number = number(count, in: language)
        switch language {
        case .english:
            let company = company(people, "with", "and")
            let start = switch kind {
            case .single: "Found one\(company) from \(time)."
            case .trip: "Found that trip\(place.map { " to \($0)" } ?? "")\(company) from \(time)."
            case .event: "Found that day\(place.map { " in \($0)" } ?? "")\(company) from \(time)."
            case .earlierYear: "Found this week in \(year)\(company)."
            case .asked: "This one was your idea."
            }
            return !kind.isSeries ? start : "\(start) \(number) of them."
        case .danish:
            let company = company(people, "med", "og")
            let start = switch kind {
            case .single: "Fandt et billede\(company) fra \(time)."
            case .trip: "Fandt den der tur\(place.map { " til \($0)" } ?? "")\(company) fra \(time)."
            case .event: "Fandt den der dag\(place.map { " i \($0)" } ?? "")\(company) fra \(time)."
            case .earlierYear: "Fandt den her uge i \(year)\(company)."
            case .asked: "Det her var din idé."
            }
            return !kind.isSeries ? start : "\(start) \(number) \(count == 1 ? "billede" : "billeder")."
        }
    }

    /// The first three, so the line stays short.
    private static func company(_ people: [String], _ with: String, _ and: String) -> String {
        let named = people.prefix(3)
        guard let last = named.last else { return "" }
        return named.count == 1 ? " \(with) \(last)" : " \(with) \(named.dropLast().joined(separator: ", ")) \(and) \(last)"
    }

    /// The one thing that changed the photo most. If it was straightened, that is always said too.
    /// Each change can be said in several ways, and the next `turn` gives another one. See `turn(of:in:among:)`.
    public static func done(_ recipe: Recipe, turn: Int = 0, in language: Language = .english) -> String {
        var changes = [change(recipe)]
        if let crop = recipe.crop, crop.angle != 0, changes[0] != .straightened { changes.insert(.straightened, at: 0) }
        return changes.map {
            let wordings = language == .danish ? $0.danish : $0.english
            return wordings[turn % wordings.count]
        }.joined(separator: " ")
    }

    /// How many photos were shown before this one, so two in a row never get the same line, and a photo keeps its line.
    public static func turn(of photo: String, in suggestion: Suggestion, among all: [Suggestion]) -> Int {
        let earlier = all.filter { other in
            guard other.id != suggestion.id, let shownAt = other.shownAt else { return false }
            return suggestion.shownAt.map { (shownAt, other.id) < ($0, suggestion.id) } ?? true
        }
        let index = suggestion.photos.filter { $0.recipe != nil }.firstIndex { $0.photo == photo } ?? 0
        return earlier.reduce(index) { $0 + $1.photos.count }
    }

    private static func change(_ recipe: Recipe) -> Change {
        if recipe.moment != nil { return .moment }
        if let touch = recipe.touch {
            switch touch.kind {
            case .fisheye: return .bulge
            case .bokeh: return .softBackground
            case .light: return .light
            }
        }
        if recipe.style.saturation == 0 { return .noColour }
        if let crop = recipe.crop { return crop.angle != 0 ? .straightened : .cropped }
        if recipe.balance.haze >= 0.05 { return .contrast }
        if recipe.balance.shadows >= 0.2 { return .shadows }
        if recipe.balance.exposure >= 0.2 { return .brighter }
        if recipe.balance.exposure <= -0.2 { return .darker }
        if recipe.style.saturation * recipe.balance.colour > 1 { return .moreColour }
        if recipe.balance.clarity >= 0.4 { return .contrast }
        return .lessColour
    }

    public static func ready(_ count: Int, in language: Language = .english) -> String {
        let number = number(count, in: language)
        return switch language {
        case .english: "\(number) \(count == 1 ? "photo" : "photos") ready."
        case .danish: "\(number) \(count == 1 ? "billede" : "billeder") klar."
        }
    }

    /// In words up to twelve, with a capital letter.
    public static func number(_ count: Int, in language: Language = .english) -> String {
        let numbers = switch language {
        case .english: ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve"]
        case .danish: ["Ét", "To", "Tre", "Fire", "Fem", "Seks", "Syv", "Otte", "Ni", "Ti", "Elleve", "Tolv"]
        }
        return numbers.indices.contains(count - 1) ? numbers[count - 1] : "\(count)"
    }

    private static func time(_ taken: Moment, now: Moment, in language: Language) -> String {
        let then = taken.date, today = now.date
        let isDanish = language == .danish
        let month = (isDanish ? danishMonths : englishMonths)[then.month - 1]
        return switch (today.year - then.year) * 12 + today.month - then.month {
        case ...0: isDanish ? "denne måned" : "this month"
        case 1: isDanish ? "sidste måned" : "last month"
        case 2...11: isDanish ? "sidste \(month)" : "last \(month)"
        default: "\(month) \(then.year)"
        }
    }

    private static let englishMonths = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]
    private static let danishMonths = [
        "januar", "februar", "marts", "april", "maj", "juni",
        "juli", "august", "september", "oktober", "november", "december",
    ]
}

/// What was done to a photo, and the ways to say it. Every one of them has to be true each time.
private struct Change: Equatable {
    var english: [String]
    var danish: [String]

    static let moment = Change(
        english: [
            "Found a sharper moment, with fewer pixels.",
            "Swapped in a sharper moment, with fewer pixels.",
            "Took a sharper moment from the video. It has fewer pixels.",
        ],
        danish: [
            "Fandt et skarpere øjeblik med færre pixels.",
            "Byttede til et skarpere øjeblik med færre pixels.",
            "Tog et skarpere øjeblik fra videoen. Det har færre pixels.",
        ]
    )
    static let bulge = Change(
        english: [
            "Gave it a slight bulge.",
            "Let the middle bulge a little.",
            "Gave it a hint of fisheye.",
        ],
        danish: [
            "Gav det en lille bule.",
            "Lod midten bule lidt ud.",
            "Gav det en snert af fiskeøje.",
        ]
    )
    static let light = Change(
        english: [
            "Put a little light on the subject.",
            "Gave the subject a bit more light.",
            "Brightened the subject a touch.",
        ],
        danish: [
            "Satte lidt lys på motivet.",
            "Gav motivet lidt mere lys.",
            "Lysnede motivet en smule.",
        ]
    )
    static let softBackground = Change(
        english: [
            "Softened the background.",
            "Blurred the background.",
            "Let the background step back a little.",
        ],
        danish: [
            "Gjorde baggrunden blød.",
            "Slørede baggrunden.",
            "Lod baggrunden træde lidt tilbage.",
        ]
    )
    static let noColour = Change(
        english: [
            "Took the colour out.",
            "Made it black and white.",
            "Left the colours out.",
        ],
        danish: [
            "Tog farven ud.",
            "Gjorde det sort-hvidt.",
            "Sprang farverne over.",
        ]
    )
    static let straightened = Change(
        english: [
            "Straightened it up.",
            "Got it standing straight.",
            "Got it level.",
            "Turned it into place.",
        ],
        danish: [
            "Rettede det op.",
            "Fik det til at stå lige.",
            "Fik det i vater.",
            "Drejede det på plads.",
        ]
    )
    static let cropped = Change(
        english: [
            "Cropped it a little.",
            "Took a little off the edges.",
            "Trimmed it a bit.",
            "Tightened the frame a little.",
        ],
        danish: [
            "Beskar det lidt.",
            "Skar lidt af kanten.",
            "Klippede lidt af det.",
            "Strammede udsnittet lidt.",
        ]
    )
    static let contrast = Change(
        english: [
            "Gave it a little more contrast.",
            "Turned the contrast up a touch.",
            "Raised the contrast slightly.",
            "Moved light and dark a little further apart.",
        ],
        danish: [
            "Gav det lidt mere kontrast.",
            "Skruede lidt op for kontrasten.",
            "Satte kontrasten en anelse op.",
            "Trak lyst og mørkt lidt fra hinanden.",
        ]
    )
    static let shadows = Change(
        english: [
            "Lifted the shadows a bit.",
            "Let a little light into the shadows.",
            "Brightened the shadows a touch.",
            "Gave the shadows a bit more light.",
            "Opened up the shadows slightly.",
        ],
        danish: [
            "Løftede skyggerne lidt.",
            "Lukkede lidt lys ind i skyggerne.",
            "Lysnede skyggerne en smule.",
            "Gav skyggerne lidt mere lys.",
            "Hentede lidt frem af skyggerne.",
        ]
    )
    static let brighter = Change(
        english: [
            "Brightened it a touch.",
            "Turned the light up a little.",
            "Gave it a bit more light.",
            "Made it slightly lighter.",
        ],
        danish: [
            "Gjorde det en anelse lysere.",
            "Skruede lidt op for lyset.",
            "Gav det lidt mere lys.",
            "Lysnede det en smule.",
        ]
    )
    static let darker = Change(
        english: [
            "Toned it down a touch.",
            "Turned the light down a little.",
            "Made it slightly darker.",
        ],
        danish: [
            "Gjorde det en anelse mørkere.",
            "Skruede lidt ned for lyset.",
            "Dæmpede lyset en smule.",
        ]
    )
    static let moreColour = Change(
        english: [
            "Brought out the colours a bit.",
            "Turned the colours up a little.",
            "Gave the colours a bit more life.",
            "Gave the colours a small push.",
        ],
        danish: [
            "Fremhævede farverne lidt.",
            "Skruede lidt op for farverne.",
            "Gav farverne lidt mere liv.",
            "Gav farverne et lille skub.",
        ]
    )
    static let lessColour = Change(
        english: [
            "Calmed the colours a bit.",
            "Turned the colours down a little.",
            "Made the colours slightly quieter.",
            "Took the colours down a notch.",
        ],
        danish: [
            "Dæmpede farverne lidt.",
            "Skruede lidt ned for farverne.",
            "Gjorde farverne lidt roligere.",
            "Tonede farverne lidt ned.",
        ]
    )
}
