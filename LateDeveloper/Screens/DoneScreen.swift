import Rules
import SwiftUI

struct DoneScreen: View {
    let suggestion: Suggestion
    let model: DarkroomModel

    private var kept: Int { model.verdicts.keep.count }
    private var binned: Int { model.verdicts.binned }

    var body: some View {
        Stage(room: kept > 0 ? .kept : .binned, title: title, line: line) {
            BigDodge(mood: kept == 0 ? .shrug : isSaving ? .idle : .pleased, height: 360)
        } actions: {
            if binned > 0, !model.isFinal {
                Button { model.putOneBack() } label: { binned == 1 ? Text("Put it back") : Text("Put one back") }
                    .buttonStyle(BigButton(fill: .white, text: .ink))
            }
            Button("Back to the darkroom") { Task { await model.close() } }.buttonStyle(BigButton())
        }
    }

    /// The full copies are still being made.
    private var isSaving: Bool { binned == 0 && suggestion.state != .saved }

    private var title: Text {
        if kept == 0 { return Text("Fair enough.") }
        if binned > 0 { return Text("Kept \(word(kept)). Binned \(word(binned)).") }
        if isSaving { return model.saving == .edit ? Text("Nearly there.") : Text("Making the full print.") }
        return kept == 1 ? Text("Saved.") : Text("Kept all \(word(kept)).")
    }

    private var line: Text {
        if kept == 0 {
            return binned == 1
                ? Text("Binned. You’ve 30 days to change your mind.") : Text("All \(word(binned)) binned. You’ve 30 days to change your mind.")
        }
        if binned > 0 { return Text("Last chance to change your mind.") }
        if isSaving, model.saving == .edit, model.copiedInstead.isEmpty { return Text("Photos will ask you first. Say no, and he saves a copy instead.") }
        if isSaving { return Text("Won’t be long. You can leave, he’ll finish it.") }
        let reasons = model.copiedInstead.values
        if reasons.contains(.notAllowed) { return Text("Photos didn’t let him edit, so he saved a copy.") }
        if reasons.contains(.notWarned) { return Text("He hadn’t warned you that your own edit would go, so he saved a copy.") }
        if reasons.contains(.cannotEdit) { return Text("He may not change all of them, so he saved a copy.") }
        return Text("This is him being thrilled.")
    }

    private func word(_ count: Int) -> String { Caption.number(count, in: .current).lowercased() }
}
