import Rules
import SwiftUI

/// What doesn't belong in the darkroom: the bin, and the log of when the app got to run.
struct MoreView: View {
    let model: DarkroomModel
    var checkForTestBuild: () async -> Bool = { await TestBuild.isThisOne() }
    @State private var isTestBuild = false
    @State private var news: WhatsNew?
    @State private var showsLog = false
    @State private var showsStatistics = false
    @State private var showsHowFar = false
    @State private var showsPeople = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.binned) { BinnedRow(suggestion: $0, model: model) }
                    if model.binned.isEmpty { Text("Empty.") }
                } header: {
                    Text("The bin")
                } footer: {
                    Text("Put something back within 30 days and he’ll develop it again.")
                }
                #if os(macOS)
                // The Mac cuts a footer off after one line.
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        EditOriginalToggle(model: model)
                        EditOriginalToggle.explanation.font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                #else
                Section { EditOriginalToggle(model: model) } footer: { EditOriginalToggle.explanation }
                #endif
                #if os(macOS)
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        WiFiToggle(model: model)
                        WiFiToggle.explanation.font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                #else
                Section { WiFiToggle(model: model) } footer: { WiFiToggle.explanation }
                #endif
                #if os(macOS)
                Section { OpenAtLoginToggle() } footer: { Text("Otherwise he only works after you’ve opened the app yourself.") }
                #endif
                Section {
                    if Freedom.isChoice { Button("How far may he go?") { showsHowFar = true } }
                    if model.people != nil { Button("People and animals") { showsPeople = true } }
                    Button("Statistics") { showsStatistics = true }
                    Button("When he got to work") { showsLog = true }
                }
                if let news { WhatsNewRow(news: news) }
                if isTestBuild { LibraryShapeRow(model: model) }
            }
            // Not in the rows themselves, because an empty section never starts its task.
            .task {
                isTestBuild = await checkForTestBuild()
                news = await WhatsNew.inThisBuild()
            }
            .navigationTitle("More")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { Button("Done") { dismiss() } }
            .sheet(isPresented: $showsHowFar) { HowFarView(model: model) }
            .sheet(isPresented: $showsPeople) { if let people = model.people { PeopleView(people: people, model: model) } }
            .sheet(isPresented: $showsStatistics) { StatisticsView(model: model) }
            .sheet(isPresented: $showsLog) { LogView(log: .forDisplay, scheduler: .shared) }
        }
        #if os(macOS)
        .frame(width: 460, height: 520)
        .onAppear { LoginItem.shared.refresh() }
        #endif
    }
}

private struct EditOriginalToggle: View {
    let model: DarkroomModel
    static var explanation: Text {
        Text("No duplicates, and the photo stays in its albums. You’ll also find it in the album “Late Developer”. With iCloud Photos, the photo changes on your other devices too. You can always revert to the original in Photos. Photos may ask you first. If you’ve edited a photo yourself, that edit goes, and he warns you first. If you say no, or it’s one he can’t edit, he saves a copy and tells you.")
    }

    var body: some View {
        Toggle("Edit the original instead of saving a copy", isOn: Binding { model.saving == .edit } set: { model.choose($0 ? .edit : .copy) })
    }
}

private struct WiFiToggle: View {
    let model: DarkroomModel
    static var explanation: Text {
        Text("Every day he fetches some of the photos that are only in iCloud, and only on power. Turn this off, and he may use mobile data too, but never in Low Data Mode.")
    }

    var body: some View {
        Toggle("Only fetch photos on Wi-Fi", isOn: Binding { model.onlyOnWiFi } set: { model.require(wiFi: $0) })
    }
}

private struct BinnedRow: View {
    let suggestion: Suggestion
    let model: DarkroomModel
    @State private var image: CGImage?
    @State private var words: Found?
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // Side by side there is no room for very large text.
        let row = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        row {
            Color.secondary.opacity(0.2)
                .overlay { if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill() } }
                .frame(width: 56, height: 56)
                .clipShape(.rect(cornerRadius: 10))
                .accessibilityHidden(true)
            Text(words?.title ?? " ")
            if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
            Button("Put back") { Task { await model.undo(suggestion) } }
                .buttonStyle(.bordered)
                // They would all sound the same.
                .accessibilityLabel(Text(verbatim: [String(localized: "Put back"), words?.title].compactMap { $0 }.joined(separator: ": ")))
                .accessibilityInputLabels([Text("Put back")])
        }
        .task(id: model.today) { words = await model.found(suggestion) }
        .task {
            if let first = suggestion.photos.first { image = await model.before(first.photo, side: 200) }
        }
    }
}
