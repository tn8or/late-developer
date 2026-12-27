import Rules
import SwiftUI

struct DoneScreen: View {
    let suggestion: Suggestion
    let model: DarkroomModel

    private var kept: Int { model.verdicts.keep.count }
    private var binned: Int { model.verdicts.binned }

    var body: some View {
        Stage(room: kept > 0 ? .kept : .binned, title: title, line: line) {
            Dodge(mood: kept == 0 ? .shrug : isSaving ? .idle : .pleased).frame(maxHeight: 360)
        } actions: {
            if binned > 0, !model.isFinal {
                Button(binned == 1 ? "Put it back" : "Put one back") { model.putOneBack() }
                    .buttonStyle(BigButton(fill: .white, text: .ink))
            }
            Button("Back to the darkroom") { Task { await model.close() } }.buttonStyle(BigButton())
        }
    }

    /// The full copies are still being made.
    private var isSaving: Bool { binned == 0 && suggestion.state != .saved }

    private var title: String {
        if kept == 0 { return "Fair enough." }
        if binned > 0 { return "Kept \(word(kept)). Binned \(word(binned))." }
        if isSaving { return "Making the full print." }
        return kept == 1 ? "Saved." : "Kept all \(word(kept))."
    }

    private var line: String {
        if kept == 0 { return "\(binned == 1 ? "Binned" : "All \(word(binned)) binned"). You’ve 30 days to change your mind." }
        if binned > 0 { return "Last chance to change your mind." }
        if isSaving { return "Won’t be long. You can leave, he’ll finish it." }
        return "This is him being thrilled."
    }

    private func word(_ count: Int) -> String { Caption.number(count).lowercased() }
}
