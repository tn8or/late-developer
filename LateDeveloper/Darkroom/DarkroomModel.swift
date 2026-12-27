import Observation
import Photos
import Rules

/// What the screens show of the darkroom.
@MainActor @Observable
final class DarkroomModel {
    private(set) var isAllowed = ApplePhotos.isAllowed
    private(set) var progress = Darkroom.Progress()
    private(set) var suggestions: [Suggestion] = []
    private(set) var isWorking = false

    private let darkroom: Darkroom?

    init(darkroom: Darkroom? = .shared) { self.darkroom = darkroom }

    /// Ready to look at, or being looked at.
    var ready: [Suggestion] {
        let now = Int64(Date.now.timeIntervalSince1970)
        return suggestions.filter { $0.state == .shown || $0.isReady(now: now) }
    }

    func ask() async {
        let answer = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        isAllowed = [.authorized, .limited].contains(answer)
        await work()
    }

    func work() async {
        await refresh()
        guard isAllowed, let darkroom, !isWorking else { return }
        isWorking = true
        await darkroom.work { _ in await self.refresh() }
        isWorking = false
        await refresh()
    }

    func refresh() async {
        guard let darkroom else { return }
        progress = await darkroom.progress
        suggestions = await darkroom.suggestions
    }

    /// Showing comes first, since only something shown can be decided on.
    func decide(_ suggestion: Suggestion, keep: Set<String>) async {
        try? await darkroom?.show(suggestion.id)
        try? await darkroom?.decide(suggestion.id, keep: keep)
        await work()
    }

    func preview(of photo: String, in suggestion: Suggestion) async -> URL? { await darkroom?.preview(of: photo, in: suggestion) }
    func before(_ photo: String) async -> CGImage? { try? await darkroom?.before(photo) }
}
