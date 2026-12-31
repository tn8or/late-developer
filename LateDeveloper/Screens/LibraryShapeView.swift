import Rules
import SwiftUI

/// When we stop taking them in, as in tools/library-shape/wrangler.json.
private let closes = Date(timeIntervalSince1970: 1_802_649_600)   // 15 February 2027

/// Opens the page below. For testing: it only shows in test builds, and goes away before the App Store (LATE-84).
struct LibraryShapeRow: View {
    let model: DarkroomModel
    @State private var isOpen = false

    var body: some View {
        if Date.now < closes {
            Section {
                Button { isOpen = true } label: { Text("Help with measuring", tableName: "LibraryShape") }
                    .sheet(isPresented: $isOpen) { LibraryShapeView(model: model) }
            }
        }
    }
}

/// Shows the whole summary of the library, and sends it if the user presses the button. Never by itself.
struct LibraryShapeView: View {
    private enum Sending { case no, going, failed }

    let model: DarkroomModel
    @State private var shape: LibraryShape?
    @State private var isEmpty = false
    @State private var sending = Sending.no
    /// The app's version when one was sent. Nothing in a summary shows that two are from the same person, so one is enough.
    @AppStorage("libraryShapeSent") private var sentVersion = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Introduction()
                if let shape {
                    Facts(shape: shape)
                    ForEach(LibraryShape.Count.allCases, id: \.self) { Counted(count: $0, steps: shape[$0]) }
                    Section { button(shape) } footer: {
                        Text("Sent along with it: \(shape.platform == .mac ? "Mac" : "iPhone"), version \(shape.app).", tableName: "LibraryShape")
                    }
                } else if isEmpty {
                    Text("There are no photos to summarise. Has Dodge been let in?", tableName: "LibraryShape")
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .navigationTitle(Text("Help with measuring", tableName: "LibraryShape"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { Button("Done") { dismiss() } }
        }
        .task {
            let photos = await model.libraryFacts()
            if photos.isEmpty { isEmpty = true } else { shape = await measure(photos) }
        }
        #if os(macOS)
        .frame(width: 460, height: 560)
        #endif
    }

    @ViewBuilder private func button(_ shape: LibraryShape) -> some View {
        if sentVersion == shape.app {
            Text("Sent. Thanks for the help.", tableName: "LibraryShape")
        } else if let mail {
            Button { Task { await send(shape, by: mail) } } label: { Text("Send the summary", tableName: "LibraryShape") }
                .disabled(sending == .going)
            if sending == .failed { Text("It didn’t get through. Try again later.", tableName: "LibraryShape") }
        } else {
            Text("This version of the app can’t send it.", tableName: "LibraryShape")
        }
    }

    /// Nil in a debug build, like the statistics.
    private var mail: StatisticsMail? {
        guard StatisticsMail.toUs != nil else { return nil }
        return URL(string: "https://latedeveloper-library-shape-temporary.tommy-eriksen.workers.dev/").map { StatisticsMail(address: $0) }
    }

    private func send(_ shape: LibraryShape, by mail: StatisticsMail) async {
        sending = .going
        if await mail.send(shape) {
            sentVersion = shape.app
            sending = .no
        } else {
            sending = .failed
        }
    }
}

/// Away from the main thread, because a large library takes a moment.
@concurrent private func measure(_ photos: [PhotoFacts]) async -> LibraryShape {
    let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    #if os(macOS)
    let platform = Report.Platform.mac
    #else
    let platform = Report.Platform.iphone   // also for an iPad: the receiver knows no more, and is soon gone (LATE-84)
    #endif
    return LibraryShape(photos, platform: platform, app: name.flatMap(StatisticsMail.version) ?? "0.0") { ProcessInfo.processInfo.systemUptime }
}

private struct Introduction: View {
    var body: some View {
        Section {
            Text("Help Dodge find your trips and busy days. For that we need to know what real photo libraries are like.", tableName: "LibraryShape")
            Text("Below is a summary of yours in round numbers. That is all there is, and nothing is sent unless you press the button at the bottom.", tableName: "LibraryShape")
            Text("Never photos, places, dates or names, and nothing that says who you are. But only a few people are testing, so we might guess that a summary is yours.", tableName: "LibraryShape")
            Text("It is kept at Cloudflare in the EU and deleted by 28 February 2027. Until then we can’t find and delete yours, because we don’t know which one it is. Write to t@latedeveloper.dk if you have questions.", tableName: "LibraryShape")
        }
    }
}

private struct Facts: View {
    let shape: LibraryShape

    var body: some View {
        Section {
            ForEach(LibraryShape.Fact.allCases, id: \.self) { FactRow(fact: $0, answer: shape[$0]) }
        } header: {
            Text("Your library", tableName: "LibraryShape")
        }
    }
}

/// Such as how many trips took 2-3 days. Nothing if there are none.
private struct Counted: View {
    let count: LibraryShape.Count
    let steps: [LibraryShape.Step]

    var body: some View {
        if !steps.isEmpty {
            Section {
                ForEach(steps, id: \.step) { step in
                    LabeledContent {
                        Text(verbatim: "× \(step.count)")
                    } label: {
                        Text(verbatim: step.step)
                    }
                }
            } header: {
                count.title
            }
        }
    }
}

private struct FactRow: View {
    let fact: LibraryShape.Fact
    let answer: String

    var body: some View {
        LabeledContent {
            switch answer {
            case "yes": Text("Yes", tableName: "LibraryShape")
            case "no": Text("No", tableName: "LibraryShape")
            case "none": Text("Unknown", tableName: "LibraryShape")
            default: Text(verbatim: answer)
            }
        } label: { title }
    }

    private var title: Text {
        switch fact {
        case .photos: Text("Photos", tableName: "LibraryShape")
        case .years: Text("Years from the first to the last", tableName: "LibraryShape")
        case .usualPlaces: Text("Number of places you usually are", tableName: "LibraryShape")
        case .moved: Text("The place you are most has changed", tableName: "LibraryShape")
        case .withoutPlace: Text("Percent without a place", tableName: "LibraryShape")
        case .placeFromNeighbour: Text("Percent of those taken near one with a place", tableName: "LibraryShape")
        case .lookedAt: Text("Percent Dodge has looked at", tableName: "LibraryShape")
        case .nearDoubles: Text("Percent of those nearly the same as the one before", tableName: "LibraryShape")
        case .usualMoments: Text("Moments when you usually take photos", tableName: "LibraryShape")
        case .todayTripsAYear: Text("Trips a year, today’s rules", tableName: "LibraryShape")
        case .proposedTripsAYear: Text("Trips a year, new rules", tableName: "LibraryShape")
        case .seconds: Text("Seconds it took to find them", tableName: "LibraryShape")
        }
    }
}

private extension LibraryShape.Count {
    /// What each step is, such as 4-7 days. The number to the right is how many there are.
    var title: Text {
        switch self {
        case .daysByDistance: Text("Days, by km from where you usually are", tableName: "LibraryShape")
        case .busyStretches: Text("Busy times, by how many times busier than usual", tableName: "LibraryShape")
        case .todayTripDays: Text("Trips by days, today’s rules", tableName: "LibraryShape")
        case .todayTripPhotos: Text("Trips by photos, today’s rules", tableName: "LibraryShape")
        case .todayTripMoments: Text("Trips by moments, today’s rules", tableName: "LibraryShape")
        case .todayTripDistance: Text("Trips by km away, today’s rules", tableName: "LibraryShape")
        case .todayTripGap: Text("Trips by longest break in hours, today’s rules", tableName: "LibraryShape")
        case .todayTripWithoutPlace: Text("Trips by percent without a place, today’s rules", tableName: "LibraryShape")
        case .todayEventPhotos: Text("Busy days by photos, today’s rules", tableName: "LibraryShape")
        case .todayEventMoments: Text("Busy days by moments, today’s rules", tableName: "LibraryShape")
        case .proposedTripDays: Text("Trips by days, new rules", tableName: "LibraryShape")
        case .proposedTripPhotos: Text("Trips by photos, new rules", tableName: "LibraryShape")
        case .proposedTripMoments: Text("Trips by moments, new rules", tableName: "LibraryShape")
        case .proposedTripDistance: Text("Trips by km away, new rules", tableName: "LibraryShape")
        case .proposedTripGap: Text("Trips by longest break in hours, new rules", tableName: "LibraryShape")
        case .proposedTripWithoutPlace: Text("Trips by percent without a place, new rules", tableName: "LibraryShape")
        case .proposedEventDays: Text("Busy days by days in a row, new rules", tableName: "LibraryShape")
        case .proposedEventPhotos: Text("Busy days by photos, new rules", tableName: "LibraryShape")
        case .proposedEventMoments: Text("Busy days by moments, new rules", tableName: "LibraryShape")
        }
    }
}
