import Photos
import Rules
import SwiftUI

extension RootView {
    /// False in tests and with made-up photos, where the user's own should be left alone.
    static var isRealThing: Bool {
        #if DEBUG
        let info = ProcessInfo.processInfo
        return info.environment["XCTestConfigurationFilePath"] == nil && !info.arguments.contains { $0.hasPrefix("-sample") }
        #else
        return true
        #endif
    }

    /// The real thing, or one screen with made-up photos when a debug build is launched with -sample and its name.
    @ViewBuilder static var forDisplay: some View {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            Color.clear   // the tests do their own work
        } else if arguments.contains("-sampleLog") {
            LogView(log: .forDisplay, scheduler: .shared)
        } else if let index = arguments.firstIndex(of: "-sample"), index + 1 < arguments.count {
            SampleView(screen: arguments[index + 1])
        } else {
            RootView(model: .shared)
        }
        #else
        RootView(model: .shared)
        #endif
    }
}

#if DEBUG
/// Goes to one screen the way a user would, with the real darkroom and drawn photos.
private struct SampleView: View {
    let screen: String
    @State private var model: DarkroomModel?

    var body: some View {
        Group {
            if screen == "libraryShape", let model {
                LibraryShapeView(model: model)
            } else if screen == "more", let model {
                MoreView(model: model)
            } else if screen.hasPrefix("people"), let model, let people = model.people {
                PeopleView(people: people, model: model)
            } else if screen == "howFar", let model {
                HowFarView(model: model)
            } else if screen == "error", let problem = WakeLog.sample.newestProblem {
                // With the button, which leads nowhere.
                ErrorReportView(entry: problem, mail: URL(string: "http://127.0.0.1:1").map { StatisticsMail(address: $0) })
            } else if screen == "statistics", let model {
                StatisticsView(model: model)
            } else if let model {
                RootView(model: model)
            } else {
                Color.clear   // an empty group never starts its task
            }
        }
        .task {
            let library = SampleLibrary(count: screen == "nothing" ? 0 : screen.hasPrefix("people") ? 12 : screen.hasSuffix("LongSeries") ? 24 : screen.hasSuffix("Series") ? 5 : screen == "drying" ? 3 : 1, isSlow: ["working", "libraryShape"].contains(screen), isTilted: screen == "lookCropped", decided: screen.hasPrefix("question") ? 9 : 0, hasJustShown: screen == "drying", isFull: screen == "stuck")
            let access: PHAuthorizationStatus = switch screen {
            case "welcome": .notDetermined
            case "refused": .denied
            default: .authorized
            }
            guard let darkroom = try? await library.darkroom() else { return }
            let defaults = UserDefaults(suiteName: "sample") ?? .standard
            defaults.removePersistentDomain(forName: "sample")   // what was answered the last time
            // "question" is about the statistics, and the others are named like "questionPeople".
            let wanted = screen == "question" ? .statistics : Setting.allCases.first { screen == "question\($0.rawValue.capitalized)" }
            if let wanted { for before in Setting.allCases.prefix(while: { $0 != wanted }) { before.settle(in: defaults) } }
            let model = DarkroomModel(darkroom: darkroom, log: screen == "stuck" ? .sample : nil, defaults: defaults, requestNotifications: {}, access: { access })
            // Before the screen is there, because that starts the work.
            if screen == "lookNamesSeries", let people = model.people {
                await people.showSample("people", darkroom)
                people.close()
            }
            self.model = model
            if ["welcome", "refused", "working", "nothing", "drying", "found", "foundSeries", "foundLongSeries", "libraryShape", "howFar", "error"].contains(screen) { return }

            if screen.hasPrefix("people") { return await model.people?.showSample(screen, darkroom) ?? () }
            if screen == "statistics" { await model.allowStatistics(true) }
            await model.start()
            // The screen may have started the work already, and then that wasn't waited for.
            for _ in 0..<600 where model.screen == .working { try? await Task.sleep(for: .milliseconds(100)) }
            guard case .found(let suggestion) = model.screen else { return }
            await model.open(suggestion)
            switch screen {
            case "lookSeries", "lookLongSeries":
                await model.judge(keep: true)
                await model.judge(keep: false)
            case "kept", "doneSeries":
                if screen == "doneSeries" { await model.judge(keep: false) }
                await model.keepTheRest()
            case "binned": await model.judge(keep: false)
            case "stuck": await model.judge(keep: true)
            case "more", "statistics", _ where screen.hasPrefix("question"):
                await model.judge(keep: false)
                await model.close()
            default: break
            }
        }
    }
}

/// Takes the cabins for faces, and those in the first seven photos for the same person.
private struct SampleRecogniser: Recogniser {
    func animals(in image: CGImage) -> (animals: [SeenAnimal], people: [Box]) { ([], []) }
    func faces(in image: CGImage, photo: String, folder: URL) -> [SeenFace] {
        let x = 0.78 - Double((Int(photo) ?? 0) * 23 % 50) / 100
        return [SeenFace(id: photo, box: Box(x: x - 0.15, y: 0.36, width: 0.24, height: 0.28))]
    }
    func groups(in folder: URL) -> [String: String] { Dictionary(uniqueKeysWithValues: (0..<12).map { ("\($0)", $0 < 7 ? "a" : "b") }) }
    func forget(photos: [String], in folder: URL) {}
    func close() {}
}

private extension PeopleModel {
    /// Goes to one of the pages by the same taps as a user.
    func showSample(_ screen: String, _ darkroom: Darkroom) async {
        if screen == "peopleAsk" { return }
        isAsking = true   // or the page goes to the list when it opens
        await turnOn()
        // Straight to the faces, because he only looks for them once every photo is developed.
        let library = SampleLibrary(count: 12, isSlow: false, isTilted: false, decided: 0)
        for photo in library.photos() {
            _ = try? await darkroom.people?.look(at: photo.id) { try await library.picture(of: photo.id, longestSide: 1_200, mayDownload: false) }
        }
        try? await darkroom.people?.regroup()
        await refresh()
        ask()
        if screen == "peopleWho" { return }
        await name("Ida")
        if screen == "peopleMet" { return }
        _ = back()
        if screen == "people" { return }
        if screen == "peopleSomeone", let first = known.first { return show(.someone(first.id)) }
        ask()
        if case .who(let who) = page, screen == "peopleWhich" { show(.whichOne(who)) }
    }
}

extension Suggestion {
    /// One photo that was looked at and turned down, for samples and tests.
    static func binned(_ id: String, now: Date = .now) -> Suggestion? {
        let now = Int64(now.timeIntervalSince1970), recipe = Recipe(balance: .none, style: StyleName.muted.style)
        return Suggestion(id: id, kind: .single, photos: [id], now: now, device: "sample")
            .developed(id, recipe: recipe, now: now)?.shown(now: now)?.decided(keep: [], now: now)
    }
}

/// Evenings by a lake last July.
private struct SampleLibrary: PhotoLibrary {
    var count: Int
    var isSlow: Bool
    var isTilted: Bool
    /// How many the user has answered already.
    var decided: Int
    /// Whether the user saw one some hours ago, so the next has to wait.
    var hasJustShown = false
    /// Whether there is no room for copies.
    var isFull = false

    /// With one suggestion made already, so that chance has no say in what is shown.
    func darkroom() async throws -> Darkroom {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        var store = try DarkroomStore(folder: folder)
        let ids = photos().map(\.id)
        if !ids.isEmpty, !isSlow {
            // On the drying line each photo is a find of its own.
            for (number, photos) in (hasJustShown ? ids.map { [$0] } : [ids]).enumerated() {
                try store.save(Suggestion(
                    id: "sample-\(number)", kind: photos.count == 1 ? .single : .trip, photos: photos,
                    now: Int64(Date.now.timeIntervalSince1970), device: "sample"
                ))
            }
        }
        for number in 0..<decided { if let old = Suggestion.binned("old-\(number)", now: .now - 2 * 86_400) { try store.save(old) } }
        if hasJustShown, let shown = Suggestion.binned("earlier", now: .now - 5 * 3_600) { try store.save(shown) }
        return try Darkroom(
            folder: folder, library: self, eyes: VisionEyes(), seed: 1,
            people: AddressBook(folder: folder.appending(path: "people"), recogniser: SampleRecogniser())
        )
    }

    func photos() -> [LibraryPhoto] {
        let july = Calendar.current.date(byAdding: .month, value: -5, to: .now) ?? .now
        return (0..<(isSlow ? 2_418 : count)).map { LibraryPhoto(id: "\($0)", taken: july + Double($0) * 7_200) }
    }

    func picture(of id: String, longestSide: Int, mayDownload: Bool) async throws -> CGImage {
        if isSlow { try await Task.sleep(for: .seconds(1)) }
        return try draw(Int(id) ?? 0, width: 1_200)
    }

    func original(of id: String, mayDownload: Bool) throws -> Data { try Picture(draw(Int(id) ?? 0, width: 1_200)).file(quality: 0.9) }
    func save(_ copy: Data, nextTo id: String, recipe: Recipe, mayDownload: Bool) throws -> String? {
        if isFull { throw CocoaError(.fileWriteOutOfSpace) }
        return nil
    }
    func removeCopy(_ id: String) {}
    func add(_ copy: Data, taken: Date) {}
    func stableIDs(for ids: [String]) -> [String: String] { Dictionary(uniqueKeysWithValues: ids.map { ($0, $0) }) }
    func ids(forStable stableIDs: [String]) -> [String: String] { Dictionary(uniqueKeysWithValues: stableIDs.map { ($0, $0) }) }

    /// A cabin by a lake, a little dark and flat. The number moves the cabin and the sun, and turns every third photo upright.
    private func draw(_ number: Int, width: Int) throws -> CGImage {
        let isUpright = number % 3 == 2
        let w = isUpright ? width * 3 / 4 : width, h = isUpright ? width : width * 3 / 4
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw PhotoLibraryError.unreadable }
        if isTilted {
            context.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
            context.rotate(by: -4 * .pi / 180)
            context.scaleBy(x: 1.15, y: 1.15)
            context.translateBy(x: -CGFloat(w) / 2, y: -CGFloat(h) / 2)
        }
        // Units of a hundredth of the photo, from the top left.
        context.translateBy(x: 0, y: CGFloat(h))
        context.scaleBy(x: CGFloat(w) / 100, y: -CGFloat(h) / 100)
        func fill(_ red: Double, _ green: Double, _ blue: Double, _ points: [(Double, Double)]) {
            context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
            context.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
            context.fillPath()
        }
        for band in 0..<50 {
            let t = Double(band) / 50, y = Double(band)
            fill(0.30 + 0.32 * t, 0.42 + 0.08 * t, 0.55 - 0.15 * t, [(0, y), (100, y), (100, y + 1.1), (0, y + 1.1)])
            fill(0.50 - 0.32 * t, 0.42 - 0.08 * t, 0.36 + 0.04 * t, [(0, y + 50), (100, y + 50), (100, y + 51.1), (0, y + 51.1)])
        }
        let sun = 15.0 + Double(number * 17 % 40), x = 78.0 - Double(number * 23 % 50)
        context.setFillColor(red: 0.85, green: 0.78, blue: 0.6, alpha: 1)
        context.fillEllipse(in: CGRect(x: sun, y: 24, width: 11, height: 11 * Double(w) / Double(h)))
        fill(0.32, 0.42, 0.44, [(0, 44), (20, 34), (38, 42), (60, 32), (80, 40), (100, 35), (100, 51), (0, 51)])
        fill(0.20, 0.34, 0.26, [(0, 50), (30, 45), (60, 48), (100, 44), (100, 53), (0, 53)])
        fill(0.24, 0.38, 0.22, [(x - 26, 64), (x, 56), (x + 40, 56), (x + 40, 70), (x - 10, 70)])
        fill(0.13, 0.24, 0.18, [(x + 14, 24), (x + 24, 60), (x + 4, 60)])
        fill(0.55, 0.20, 0.16, [(x - 14, 48), (x + 6, 48), (x + 6, 62), (x - 14, 62)])
        fill(0.17, 0.13, 0.15, [(x - 17, 49), (x - 4, 38), (x + 9, 49)])
        fill(0.75, 0.68, 0.45, [(x - 11, 51), (x - 6, 51), (x - 6, 56), (x - 11, 56)])
        fill(0.48, 0.36, 0.24, [(38, 100), (50, 66), (55, 66), (62, 100)])
        guard let image = context.makeImage() else { throw PhotoLibraryError.unreadable }
        return image
    }
}
#endif
