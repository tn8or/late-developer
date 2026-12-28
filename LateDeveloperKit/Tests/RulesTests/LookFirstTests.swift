import Rules
import Testing

/// Which photos to look at before the rest. Only Apple uses it, so it isn't in shared-tests.
struct LookFirstTests {
    private let now = Moment(seconds: 1_800_000_000, offset: 0)

    private func photos(_ name: String, _ count: Int, daysAgo: Int64, every: Int64, latitude: Double, seen: Bool) -> [PhotoFacts] {
        (0..<count).map {
            PhotoFacts(
                id: "\(name)-\($0)", taken: Moment(seconds: now.seconds - daysAgo * 86_400 + Int64($0) * every, offset: 0),
                latitude: latitude, longitude: 10, isSeen: seen
            )
        }
    }

    private var home: [PhotoFacts] { photos("home", 120, daysAgo: 400, every: 3 * 86_400, latitude: 55, seen: true) }

    @Test func theLargestTripComesFirst() {
        let small = photos("small", 9, daysAgo: 300, every: 3_600, latitude: 58, seen: false)
        let large = photos("large", 20, daysAgo: 200, every: 3_600, latitude: 59, seen: false)
        #expect(SeriesFinder.toLookAt(home + small + large, now: now) == large.map(\.id))
    }

    @Test func onlyWhatIsLeftOfIt() {
        var trip = photos("trip", 10, daysAgo: 200, every: 3_600, latitude: 59, seen: false)
        for i in 0..<5 { trip[i].isSeen = true }
        #expect(SeriesFinder.toLookAt(home + trip, now: now) == trip[5...].map(\.id))
    }

    @Test func nothingWhenATripIsReady() {
        let ready = photos("ready", 9, daysAgo: 300, every: 3_600, latitude: 58, seen: true)
        let other = photos("other", 20, daysAgo: 200, every: 3_600, latitude: 59, seen: false)
        #expect(SeriesFinder.toLookAt(home + ready + other, now: now).isEmpty)
    }

    @Test func notATripWithTooManyOutOfReach() {
        let small = photos("small", 9, daysAgo: 300, every: 3_600, latitude: 58, seen: false)
        let large = photos("large", 20, daysAgo: 200, every: 3_600, latitude: 59, seen: false)
        #expect(SeriesFinder.toLookAt(home + small + large, outOfReach: ["large-0", "large-1", "large-2"], now: now) == small.map(\.id))
        #expect(SeriesFinder.toLookAt(home + small + large, outOfReach: ["large-0", "large-1"], now: now) == large[2...].map(\.id))
    }

    @Test func whatIsOnATripBelongsTogether() {
        let trip = photos("trip", 9, daysAgo: 200, every: 3_600, latitude: 59, seen: false)
        #expect(SeriesFinder.together(home + trip) == Set(trip.map(\.id)))
    }

    @Test func notATripThatHasBeenOffered() {
        var told = photos("told", 9, daysAgo: 200, every: 3_600, latitude: 59, seen: false)
        told[0].wasInSeries = true
        #expect(SeriesFinder.toLookAt(home + told, now: now).isEmpty)
    }
}
