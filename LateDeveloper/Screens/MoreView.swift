import Rules
import SwiftUI

/// What doesn't belong in the darkroom: the bin, and the log of when iOS let the app run.
struct MoreView: View {
    let model: DarkroomModel
    @State private var showsLog = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.binned) { BinnedRow(suggestion: $0, model: model) }
                    if model.binned.isEmpty { Text("Empty.").foregroundStyle(.secondary) }
                } header: {
                    Text("The bin")
                } footer: {
                    Text("Put something back within 30 days and he’ll develop it again.")
                }
                Section { Button("When he got to work") { showsLog = true } }
            }
            .navigationTitle("More")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $showsLog) { LogView(log: .forDisplay, scheduler: .shared) }
        }
    }
}

private struct BinnedRow: View {
    let suggestion: Suggestion
    let model: DarkroomModel
    @State private var image: CGImage?
    @State private var words: Found?

    var body: some View {
        HStack(spacing: 12) {
            Color.secondary.opacity(0.2)
                .overlay { if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(words?.title ?? " ")
            Spacer(minLength: 0)
            Button("Put back") { Task { await model.undo(suggestion) } }.buttonStyle(.bordered)
        }
        .task {
            words = await model.found(suggestion)
            if let first = suggestion.photos.first { image = await model.before(first.photo, side: 200) }
        }
    }
}
