import CoreGraphics
import ImageIO
import Observation
import SwiftUI

/// Tries Apple's tool for faces on a real phone, because it stopped the whole app in the simulator. For testing: it only shows
/// in test builds, never opens the user's photos, and goes away before the App Store (LATE-127).
@MainActor @Observable
final class FaceToolTrial {
    enum Place: String, Codable { case open, refresh, processing }
    enum Outcome: String, Codable { case running, finished, cutOff, stopped }

    struct Run: Codable, Equatable {
        var place: Place
        var start = Date.now
        var version = AddressBook.version
        var outcome = Outcome.running
        /// Times the tool answered, times it found the one face there is, and times it failed in the ordinary way.
        var answers = 0, faces = 0, errors = 0
        var error: String?
        var seconds = 0.0
    }

    private struct Record: Codable {
        var runs: [Run] = []   // newest first
        /// The kinds of background run it still has to be tried in.
        var waits: Set<Place> = []
    }

    static let shared = FaceToolTrial(folder: .applicationSupportDirectory.appending(path: "FaceToolTrial")) { FaceToolTrial.tryRealTool }
    nonisolated static let times = 20

    private var record = Record()
    private(set) var isRunning = false
    private(set) var writeError: String?
    @ObservationIgnored private let folder: URL
    /// Makes a new tool, which then says how many faces it finds each time it is asked.
    @ObservationIgnored private let makeTool: @MainActor () -> (@Sendable (_ time: Int, _ folder: URL) async throws -> Int)

    var runs: [Run] { record.runs }
    var isWaiting: Bool { !record.waits.isEmpty }

    /// A run that is still marked as running belongs to a process that no longer exists.
    init(folder: URL, makeTool: @escaping @MainActor () -> (@Sendable (Int, URL) async throws -> Int)) {
        self.folder = folder
        self.makeTool = makeTool
        guard let data = try? Data(contentsOf: file), var old = try? JSONDecoder().decode(Record.self, from: data) else { return }
        if old.runs.contains(where: { $0.outcome == .running }) {
            for i in old.runs.indices where old.runs[i].outcome == .running { old.runs[i].outcome = .stopped }
            // Once is enough to know.
            old.waits = []
        }
        try? write(old)
    }

    /// Now, while the app is open, and then once in each kind of background run.
    func start() async {
        guard !isRunning else { return }
        await run(in: .open, waits: [.refresh, .processing])
    }

    /// Does nothing unless the user has started it.
    func continueInBackground(_ place: Place) async {
        guard !isRunning, record.waits.contains(place) else { return }
        await run(in: place, waits: record.waits.subtracting([place]))
    }

    private func run(in place: Place, waits: Set<Place>) async {
        isRunning = true
        defer { isRunning = false }
        let photos = folder.appending(path: "faces")
        defer { try? FileManager.default.removeItem(at: photos) }
        do {
            // On disk before the tool is asked, or a stop couldn't be told from a run that never was.
            var next = record
            next.runs.insert(Run(place: place), at: 0)
            next.waits = waits
            try write(next)
            try? FileManager.default.removeItem(at: photos)
            try FileManager.default.createDirectory(at: photos, withIntermediateDirectories: true)
            let ask = makeTool(), clock = ContinuousClock(), started = clock.now
            for time in 0..<Self.times where !Task.isCancelled {
                next = record
                do {
                    let faces = try await ask(time, photos)
                    next.runs[0].answers += 1
                    if faces == 1 { next.runs[0].faces += 1 }
                } catch {
                    if Task.isCancelled { break }
                    next.runs[0].errors += 1
                    next.runs[0].error = String(describing: error)
                }
                next.runs[0].seconds = (clock.now - started) / .seconds(1)
                try write(next)
            }
            next = record
            next.runs[0].outcome = Task.isCancelled ? .cutOff : .finished
            try write(next)
        } catch {
            writeError = error.localizedDescription
        }
    }

    private var file: URL { folder.appending(path: "trial.json") }

    private func write(_ next: Record) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Must be writable while the phone is locked.
        try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        record = next
        writeError = nil
    }

    /// As `AddressBook` does it: animals first, then faces, and sorting them at the end.
    private static var tryRealTool: @Sendable (Int, URL) async throws -> Int {
        let recogniser = AppleRecogniser()
        return { time, folder in
            // A portrait from NASA, in the public domain.
            guard let file = Bundle.main.url(forResource: "face-tool-trial", withExtension: "jpg"),
                  let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw RecogniserError.unreadable }
            _ = try await recogniser.animals(in: image)
            let faces = try await recogniser.faces(in: image, photo: "\(time)", folder: folder)
            if time == FaceToolTrial.times - 1 {
                _ = try await recogniser.groups(in: folder)
                await recogniser.close()
            }
            return faces.count
        }
    }
}

#if os(iOS)
struct FaceToolTrialRow: View {
    @State private var isTestBuild = false
    @State private var isOpen = false

    var body: some View {
        Section {
            if isTestBuild {
                Button { isOpen = true } label: { Text("Try the face tool", tableName: "FaceToolTrial") }
            }
        }
        .task { isTestBuild = await TestBuild.isThisOne() }
        .sheet(isPresented: $isOpen) { FaceToolTrialView(trial: .shared) }
    }
}

private struct FaceToolTrialView: View {
    let trial: FaceToolTrial
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Apple’s tool for recognising faces has made the app close by itself on a computer. Here we find out if it does so on your phone.", tableName: "FaceToolTrial")
                    Text("It only looks at a portrait that comes with the app, never at your photos. Nothing is sent.", tableName: "FaceToolTrial")
                    Text("If the app closes by itself, open it again and look here.", tableName: "FaceToolTrial")
                }
                Section {
                    Button { Task { await trial.start() } } label: {
                        if trial.isRunning { Text("Trying…", tableName: "FaceToolTrial") } else { Text("Try it now", tableName: "FaceToolTrial") }
                    }
                    .disabled(trial.isRunning)
                } footer: {
                    if let error = trial.writeError {
                        Text(verbatim: error)
                    } else if trial.isWaiting {
                        Text("Now it also has to be tried while the app is closed. That happens by itself, most often at night on the charger. Don’t swipe the app away.", tableName: "FaceToolTrial")
                    }
                }
                Section { ForEach(trial.runs, id: \.start) { RunRow(run: $0) } }
            }
            .navigationTitle(Text("Try the face tool", tableName: "FaceToolTrial"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}

private struct RunRow: View {
    let run: FaceToolTrial.Run

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                place
                Spacer()
                outcome.foregroundStyle(run.outcome == .stopped || run.errors > 0 ? Color.red : Color.secondary)
            }
            Text("Found the face \(run.faces) of \(FaceToolTrial.times) times, \(run.errors) errors", tableName: "FaceToolTrial")
                .font(.footnote).foregroundStyle(.secondary)
            Text(verbatim: "\(run.start.formatted(date: .abbreviated, time: .shortened)) · \(run.seconds.formatted(.number.precision(.fractionLength(1)))) s · \(run.version)")
                .font(.footnote).foregroundStyle(.secondary)
            if let error = run.error { Text(verbatim: error).font(.footnote).foregroundStyle(.secondary) }
        }
    }

    private var place: Text {
        switch run.place {
        case .open: Text("App open", tableName: "FaceToolTrial")
        case .refresh: Text("App closed, short run", tableName: "FaceToolTrial")
        case .processing: Text("App closed, on the charger", tableName: "FaceToolTrial")
        }
    }

    private var outcome: Text {
        switch run.outcome {
        case .running: Text("Trying…", tableName: "FaceToolTrial")
        case .finished: Text("Got to the end", tableName: "FaceToolTrial")
        case .cutOff: Text("The time ran out", tableName: "FaceToolTrial")
        case .stopped: Text("The app stopped", tableName: "FaceToolTrial")
        }
    }
}
#endif
