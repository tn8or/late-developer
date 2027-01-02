import Rules
import SwiftUI

struct DoneScreen: View {
    let suggestion: Suggestion
    let model: DarkroomModel
    /// Photos has been asking for a while, so the user may not have seen it.
    @State private var hasAskedLong = false
    @State private var problem: WakeEntry?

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
            if isStuck {
                Button("Try again") { Task { await model.tryAgain() } }.buttonStyle(BigButton(fill: .white, text: .ink))
            }
            if model.saving == .edit, isStuck || isSaving && hasAskedLong && model.editing == .asking {
                Button("Save copies instead") { Task { await model.takeCopies() } }.buttonStyle(BigButton(fill: .white, text: .ink))
            }
            Button("Back to the darkroom") { Task { await model.close() } }.buttonStyle(BigButton())
            if isStuck, let newest = model.newestProblem {
                Button("Send the error to the developer") { problem = newest }.buttonStyle(TextButton())
            }
        }
        .sheet(item: $problem) { ErrorReportView(entry: $0) }
        .task(id: model.editing) {
            hasAskedLong = false
            guard model.editing == .asking, (try? await Task.sleep(for: .seconds(15))) != nil else { return }
            hasAskedLong = true
        }
    }

    /// The full copies are still being made.
    private var isSaving: Bool { binned == 0 && suggestion.state != .saved }

    /// Some couldn't be saved, and he isn't at them now.
    private var isStuck: Bool { isSaving && model.editing == nil && !model.failedCopies.isEmpty }

    private var title: Text {
        if kept == 0 { return Text("Fair enough.") }
        if binned > 0 { return Text("Kept \(word(kept)). Binned \(word(binned)).") }
        if isStuck { return Text("Not quite.") }
        if isSaving { return model.saving == .edit ? Text("Nearly there.") : Text("Making the full print.") }
        return kept == 1 ? Text("Saved.") : Text("Kept all \(word(kept)).")
    }

    private var line: Text {
        if kept == 0 {
            return binned == 1
                ? Text("Binned. You’ve 30 days to change your mind.") : Text("All \(word(binned)) binned. You’ve 30 days to change your mind.")
        }
        if binned > 0 { return Text("Last chance to change your mind.") }
        if isSaving, let stage = model.editing { return line(stage) }
        if isStuck {
            return kept == 1
                ? Text("He couldn’t get it ready, so it isn’t saved yet. You’ve still kept it.")
                : Text("He couldn’t get all of them ready, so some aren’t saved yet. You’ve still kept them.")
        }
        if isSaving { return Text("Won’t be long. You can leave, he’ll finish it.") }
        let reasons = model.copiedInstead.values
        if reasons.contains(.notAllowed) { return Text("Photos didn’t let him edit, so he saved a copy.") }
        if reasons.contains(.notWarned) { return Text("He hadn’t warned you that your own edit would go, so he saved a copy.") }
        if reasons.contains(.cannotEdit) { return Text("He may not change all of them, so he saved a copy.") }
        return Text("This is him being thrilled.")
    }

    private func line(_ stage: Editing) -> Text {
        switch stage {
        case .developing(_, 1): Text("He’s developing it at full size. Photos may ask you when he’s ready.")
        case .developing(let number, let all): Text("He’s developing photo \(number) of \(all). Photos may ask you when they’re all ready.")
        case .preparing(_, 1, _): Text("He’s getting it ready for Photos, which may ask you in a moment.")
        case .preparing(let number, let all, true):
            Text("He couldn’t get the last one ready, so he’s trying photo \(number) of \(all).")
        case .preparing(let number, let all, false): Text("He’s getting photo \(number) of \(all) ready for Photos, which may ask you once about all of them.")
        case .asking where hasAskedLong:
            Text("Photos hasn’t answered yet. It may be waiting for you, so look for its question, also behind the other windows, or quit the app and open it again. Nothing is lost.")
        case .asking: Text("It’s up to Photos now. If it asks and you say no, he saves a copy instead.")
        }
    }

    private func word(_ count: Int) -> String { Caption.number(count, in: .current).lowercased() }
}
