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
    /// With `stays` the text is for somewhere it can be read on another day, such as a notification, so it doesn't say "today".
    public static func found(
        _ kind: Suggestion.Kind, taken: Moment, now: Moment, count: Int, place: String? = nil, people: [String] = [],
        in language: Language = .english, stays: Bool = false
    ) -> String {
        // A series can last for days, so only a single photo is from one of them.
        let time = (kind.isSeries || stays ? nil : day(taken, now: now, in: language)) ?? time(taken, now: now, in: language)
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

    /// Nil if it is another day, or if it isn't the same day where the photo was taken as where the user is now.
    private static func day(_ taken: Moment, now: Moment, in language: Language) -> String? {
        guard taken.day == Moment(seconds: taken.seconds, offset: now.offset).day else { return nil }
        let isDanish = language == .danish
        return switch now.day - taken.day {
        case 0: isDanish ? "i dag" : "today"
        case 1: isDanish ? "i går" : "yesterday"
        case 2: isDanish ? "i forgårs" : "the day before yesterday"
        default: nil
        }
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
