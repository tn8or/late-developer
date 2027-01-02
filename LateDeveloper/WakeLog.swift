import Foundation
import Observation

/// The log on disk, one small file per entry, so a killed run costs at most its last heartbeat.
@MainActor @Observable
final class WakeLog {
    static let shared = WakeLog(folder: .applicationSupportDirectory.appending(path: "WakeLog"))

    private(set) var entries: [WakeEntry] = []   // newest first
    private(set) var writeError: String?
    @ObservationIgnored private let folder: URL

    /// Reads the log. Anything still marked as running belongs to a process that no longer exists.
    init(folder: URL) {
        self.folder = folder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            entries = files.filter { $0.pathExtension == "json" }
                .compactMap { try? JSONDecoder().decode(WakeEntry.self, from: Data(contentsOf: $0)) }
                .sorted { $0.start > $1.start }
        } catch {
            writeError = error.localizedDescription
        }
        for var entry in entries where entry.outcome == .running {
            entry.outcome = .killed
            save(entry)
        }
    }

    func entry(_ id: UUID) -> WakeEntry? { entries.first { $0.id == id } }

    /// The newest run in which something went wrong.
    var newestProblem: WakeEntry? { entries.first { $0.problem != nil } }

    func save(_ entry: WakeEntry) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            entries.insert(entry, at: 0)
        }
        do {
            // Must be writable while the phone is locked.
            try JSONEncoder().encode(entry).write(
                to: folder.appending(path: "\(entry.id.uuidString).json"),
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            writeError = nil
        } catch {
            writeError = error.localizedDescription
        }
    }
}
