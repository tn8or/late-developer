import Rules
import SwiftUI

extension RootView {
    /// What the app's window holds: the app, or a page for the App Store pictures when a debug build is asked for one.
    @ViewBuilder static var forWindow: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-landscape") {
            OnItsSide { asked }
        } else {
            asked
        }
        #else
        forDisplay
        #endif
    }

    #if DEBUG
    @ViewBuilder private static var asked: some View {
        if let page = StorePage.asked { StoreSampleView(page: page) } else { forDisplay }
    }
    #endif
}

#if DEBUG
/// For pictures of an iPad on its side, because the simulator can't be turned from the command line, and iPadOS
/// doesn't turn when the app asks. The screen is laid out as on its side and drawn smaller, across the middle, and
/// the picture is cut to it afterwards. Turning it a quarter instead makes iPadOS blur everything as it scrolls by
/// the edge. Sheets stay upright.
private struct OnItsSide<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        GeometryReader { space in
            content
                .frame(width: space.size.height, height: space.size.width)
                .clipped()
                .scaleEffect(space.size.width / space.size.height)
                .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        .ignoresSafeArea()
    }
}
#endif

#if DEBUG
/// The pages in the App Store pictures, named as in design/screenshots/frame.mjs.
private enum StorePage: String {
    case found = "01-found", beforeAndAfter = "02-before-and-after", trip = "03-trip"
    case oneByOne = "04-one-by-one", working = "05-working", saved = "06-saved"

    /// A debug build is asked with -sampleStore and the page, -photos and the folder with the demo photos,
    /// and -done and the file to write when the page is ready. On a Mac that file holds the number of the window.
    static var asked: StorePage? { UserDefaults.standard.string(forKey: "sampleStore").flatMap(StorePage.init) }
    var isTrip: Bool { self == .trip || self == .oneByOne }
}

/// Goes to a page the way a user would. The demo photos are picked out beforehand, and the real darkroom develops them.
private struct StoreSampleView: View {
    let page: StorePage
    @State private var model: DarkroomModel?

    var body: some View {
        Group {
            if let model { RootView(model: model).environment(\.lookStart, 0.5) } else { Color.clear }   // an empty group never starts its task
        }
        .task {
            findRoom()
            do {
                try await go()
                // The pictures are read after the page is shown, and Dodge needs a moment to settle.
                try await Task.sleep(for: .seconds(5))
                try finish()
            } catch {
                print("No picture of \(page.rawValue): \(error)")
                fflush(stdout)
            }
        }
    }

    private func go() async throws {
        let library = DemoLibrary(folder: try argument("photos"), isTrip: page.isTrip, isEndless: page == .working)
        let model = DarkroomModel(
            darkroom: try library.darkroom(), defaults: UserDefaults(suiteName: "sample") ?? .standard,
            requestNotifications: {}, access: { .authorized }
        )
        self.model = model
        if page == .working {
            // The button for notifications comes a moment later.
            for _ in 0..<50 where !model.mayAskToNotify { try await Task.sleep(for: .milliseconds(200)) }
            return
        }

        await model.start()
        guard case .found(let suggestion) = model.screen else { throw PhotoLibraryError.unreadable }
        if page == .found || page == .trip { return }
        await model.open(suggestion)
        if page == .beforeAndAfter { return }
        await model.judge(keep: true)
        if page == .oneByOne { return }
        while model.suggestions.first?.state != .saved { try await Task.sleep(for: .milliseconds(200)) }
    }

    private func argument(_ name: String) throws -> URL {
        guard let path = UserDefaults.standard.string(forKey: name) else { throw CocoaError(.fileNoSuchFile) }
        return URL(filePath: path)
    }

    private func finish() throws {
        #if os(macOS)
        let window = NSApp.windows.first(where: \.canBecomeMain)?.windowNumber
        try Data("\(window ?? 0)".utf8).write(to: argument("done"), options: .atomic)
        #else
        try Data().write(to: argument("done"))
        #endif
    }

    /// The Macs in CI have a small screen and an extra one that is sharp. See design/screenshots/retina.m.
    private func findRoom() {
        #if os(macOS)
        guard let window = NSApp.windows.first(where: \.canBecomeMain),
              let screen = NSScreen.screens.first(where: { $0.backingScaleFactor > 1 }) ?? NSScreen.main else { return }
        let size = CGSize(width: 560, height: 820)
        window.setFrame(CGRect(x: screen.visibleFrame.minX + 40, y: screen.visibleFrame.maxY - size.height - 40, width: size.width, height: size.height), display: true)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        #endif
    }
}

/// The photos in design/photos/originals, and nothing else.
private struct DemoLibrary: PhotoLibrary {
    let folder: URL
    let isTrip: Bool
    /// He never gets through it.
    let isEndless: Bool

    /// With the suggestion made already, so that chance has no say in what is shown.
    func darkroom() throws -> Darkroom {
        let place = URL.temporaryDirectory.appending(path: UUID().uuidString)
        var store = try DarkroomStore(folder: place)
        if !isEndless {
            try store.save(Suggestion(
                id: "store", kind: isTrip ? .trip : .single, photos: demoPhotos.map(\.id), now: Int64(Date.now.timeIntervalSince1970), device: "sample"
            ))
        }
        return try Darkroom(folder: place, library: self, eyes: VisionEyes(), seed: 1)
    }

    /// Taken when they were in real life. See design/photos/README.md.
    private var demoPhotos: [LibraryPhoto] {
        func photo(_ name: String, _ year: Int, _ month: Int, _ day: Int, _ hour: Int) -> LibraryPhoto {
            let time = DateComponents(year: year, month: month, day: day, hour: hour, minute: 10)
            return LibraryPhoto(id: name, taken: Calendar(identifier: .gregorian).date(from: time) ?? .now)
        }
        if !isTrip { return [photo("rabbit", 2026, 7, 12, 14)] }
        return ["beacon", "beach", "truck", "steps", "boat"].enumerated().map { photo($1, 2017, 4, 14, 11 + $0) }
    }

    func photos() async -> [LibraryPhoto] {
        if isEndless { try? await Task.sleep(for: .seconds(3_600)) }
        return demoPhotos
    }

    private func file(_ id: String) -> URL { folder.appending(path: id + ".jpg") }
    func picture(of id: String, longestSide: Int, mayDownload: Bool) throws -> CGImage {
        guard let image = thumbnail(of: file(id), longestSide: longestSide) else { throw PhotoLibraryError.unreadable }
        return image
    }
    func original(of id: String, mayDownload: Bool) throws -> Data { try Data(contentsOf: file(id)) }
    func save(_ copy: Data, nextTo id: String, recipe: Recipe, mayDownload: Bool) -> String? { nil }
    func removeCopy(_ id: String) {}
    func add(_ copy: Data, taken: Date) {}
    func stableIDs(for ids: [String]) -> [String: String] { Dictionary(uniqueKeysWithValues: ids.map { ($0, $0) }) }
    func ids(forStable stableIDs: [String]) -> [String: String] { Dictionary(uniqueKeysWithValues: stableIDs.map { ($0, $0) }) }
}
#endif
