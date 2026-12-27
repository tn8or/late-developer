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

/// The app's voice: British English, short, a little dry. Built from what is known, so it is always true.
public enum Caption {
    /// `person` only when the user has named them. A missing fact is left out.
    public static func found(_ kind: Suggestion.Kind, taken: Moment, now: Moment, count: Int, place: String? = nil, person: String? = nil) -> String {
        let company = person.map { " with \($0)" } ?? ""
        let time = time(taken, now: now)
        let start = switch kind {
        case .single: "Found one\(company) from \(time)."
        case .trip: "Found that trip\(place.map { " to \($0)" } ?? "")\(company) from \(time)."
        case .event: "Found that day\(place.map { " in \($0)" } ?? "")\(company) from \(time)."
        case .earlierYear: "Found this week in \(taken.date.year)\(company)."
        case .asked: "This one was your idea."
        }
        return !kind.isSeries ? start : "\(start) \(number(count)) of them."
    }

    /// The one thing that changed the photo most.
    public static func done(_ recipe: Recipe) -> String {
        if let touch = recipe.touch {
            switch touch.kind {
            case .fisheye: return "Gave it a slight bulge."
            case .light: return "Put a little light on the subject."
            case .bokeh: return "Softened the background."
            }
        }
        if recipe.style.saturation == 0 { return "Took the colour out." }
        if let crop = recipe.crop { return crop.angle != 0 ? "Levelled the horizon." : "Cropped it a little." }
        if recipe.balance.haze >= 0.05 { return "Gave it a little more contrast." }
        if recipe.balance.shadows >= 0.2 { return "Lifted the shadows a bit." }
        if recipe.balance.exposure >= 0.2 { return "Brightened it a touch." }
        if recipe.balance.exposure <= -0.2 { return "Toned it down a touch." }
        if recipe.style.saturation * recipe.balance.colour > 1 { return "Brought out the colours a bit." }
        if recipe.balance.clarity >= 0.4 { return "Gave it a little more contrast." }
        return "Calmed the colours a bit."
    }

    public static func ready(_ count: Int) -> String { "\(number(count)) \(count == 1 ? "photo" : "photos") ready." }

    private static func time(_ taken: Moment, now: Moment) -> String {
        let then = taken.date, today = now.date
        let month = months[then.month - 1]
        return switch (today.year - then.year) * 12 + today.month - then.month {
        case ...0: "this month"
        case 1: "last month"
        case 2...11: "last \(month)"
        default: "\(month) \(then.year)"
        }
    }

    private static func number(_ count: Int) -> String {
        numbers.indices.contains(count - 1) ? numbers[count - 1] : "\(count)"
    }

    private static let numbers = ["One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve"]
    private static let months = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]
}
