import Rules
import SwiftUI

/// A plain first version, to try the darkroom before the real screens are built.
struct DarkroomView: View {
    @State private var model = DarkroomModel()

    var body: some View {
        List {
            if !model.isAllowed {
                Section {
                    Button("Let it look through your photos") { Task { await model.ask() } }
                } footer: {
                    Text("Everything happens on this iPhone. Your originals are never changed. If you said no earlier, turn it on in Settings.")
                }
            }
            Section {
                LabeledContent("Looked at", value: "\(model.progress.looked) of \(model.progress.photos)")
            } footer: {
                if model.isWorking { Text("Working. You can leave, it carries on when the phone charges.") }
            }
            ForEach(model.ready) { SuggestionSection(suggestion: $0, model: model) }
        }
        .navigationTitle("Photos")
        .task { await model.work() }
    }
}

private struct SuggestionSection: View {
    let suggestion: Suggestion
    let model: DarkroomModel
    @State private var leftOut: Set<String> = []

    private var developed: [SuggestedPhoto] { suggestion.photos.filter { $0.recipe != nil } }

    var body: some View {
        Section {
            ForEach(developed, id: \.photo) { photo in
                VStack(alignment: .leading) {
                    BeforeAndAfter(photo: photo.photo, suggestion: suggestion, model: model)
                    if let recipe = photo.recipe { Text(Caption.done(recipe)) }
                    if developed.count > 1 {
                        Toggle("Keep this one", isOn: Binding(
                            get: { !leftOut.contains(photo.photo) },
                            set: { if $0 { leftOut.remove(photo.photo) } else { leftOut.insert(photo.photo) } }
                        ))
                    }
                }
            }
            Button("Keep") {
                Task { await model.decide(suggestion, keep: Set(developed.map(\.photo)).subtracting(leftOut)) }
            }
            Button("Not this time", role: .destructive) { Task { await model.decide(suggestion, keep: []) } }
        } header: {
            Text(suggestion.kind == .single ? "One photo" : "\(developed.count) photos")
        }
        .buttonStyle(.borderless)
    }
}

/// Hold to see the original.
private struct BeforeAndAfter: View {
    let photo: String
    let suggestion: Suggestion
    let model: DarkroomModel
    @State private var after: CGImage?
    @State private var before: CGImage?
    @State private var showsBefore = false

    var body: some View {
        Group {
            if let image = showsBefore ? before ?? after : after {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                Color.secondary.opacity(0.2).aspectRatio(4 / 3, contentMode: .fit)
            }
        }
        .onLongPressGesture(minimumDuration: .infinity) {} onPressingChanged: { showsBefore = $0 }
        .accessibilityLabel(showsBefore ? "Before" : "After")
        .task {
            if let url = await model.preview(of: photo, in: suggestion), let data = try? Data(contentsOf: url) {
                after = try? Picture(file: data).image()
            }
            before = await model.before(photo)
        }
    }
}
