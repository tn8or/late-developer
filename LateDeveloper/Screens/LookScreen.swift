import Rules
import SwiftUI

/// Before and after, one photo at a time, with the whole series below.
struct LookScreen: View {
    let suggestion: Suggestion
    let model: DarkroomModel
    /// How far the handle was dragged on this photo, or nil if it wasn't.
    @State private var dragged: Double?
    @Environment(\.lookStart) private var start
    @State private var closeUp: CloseUp.Photo?
    @State private var words: Found?
    /// When the photos of a series were taken, for VoiceOver.
    @State private var dates: [String: Date] = [:]
    /// The photo on screen, as the address book knows it.
    @State private var here: String?
    /// Whether the original of the photo on screen can be edited, if that is what the user wants.
    @State private var mayEdit: MayEdit?
    @State private var isChecking = false
    @State private var warning: Warning?
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var position: Double { dragged ?? start }
    private var verdicts: Verdicts { model.verdicts }
    private var isSeries: Bool { verdicts.photos.count > 1 }
    private var photo: SuggestedPhoto? {
        suggestion.photos.first { verdicts.photos.indices.contains(verdicts.current) && $0.photo == verdicts.photos[verdicts.current] }
    }

    private var title: Text {
        isSeries ? Text("\(verdicts.current + 1) of \(verdicts.photos.count)") : Text("Before and after")
    }

    var body: some View {
        Stage(room: .looking, title: title, isWide: true) {
            if let photo, let recipe = photo.recipe {
                Compare(
                    photo: photo.photo, recipe: recipe, suggestion: suggestion, model: model, isSeries: isSeries, hasNames: hasNames,
                    name: name,
                    position: Binding { position } set: { dragged = $0 }
                ) { closeUp = $0 }
                    .id(photo.photo)
                    .modifier(DodgeOnTop(gaze: position * 2 - 1, hasFilm: !isSeries))
                    .frame(maxWidth: .infinity)
            }
        } actions: {
            DodgeOnButtons(gaze: position * 2 - 1, hasFilm: !isSeries)
            if isSeries { film.disabled(isChecking) }
            // Side by side there is no room for very large text.
            let row = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            row {
                Button("Bin it") { judge(keep: false) }
                    .buttonStyle(BigButton(fill: .white, text: .ink))
                    .keyboardShortcut(.delete, modifiers: [])
                Button("Keep it") { judge(keep: true) }
                    .buttonStyle(BigButton(fill: .sunny, text: .ink))
                    .keyboardShortcut(.return, modifiers: [])
            }
            .disabled(isChecking)
            if isSeries {
                Button { keep(verdicts.photos.filter { verdicts.isKept($0) == nil }) { await model.keepTheRest() } } label: {
                    verdicts.undecided == verdicts.photos.count
                        ? Text("Keep all \(Caption.number(verdicts.photos.count, in: .current).lowercased())") : Text("Keep the rest")
                }
                .buttonStyle(TextButton())
                .disabled(isChecking)
            }
            if let people = model.people, hasNames {
                NamesInPhoto(named: named, strangers: strangers, people: people) { words = await model.found(suggestion) }
            }
            note.font(.small).frame(maxWidth: .infinity)
        }
        .overlay(alignment: .topLeading) {
            CornerButton(title: "Back", symbol: "chevron.left") { Task { await model.close() } }
                .foregroundStyle(.white)
                .padding(.leading, 8)
                .besideWindowControls()
        }
        .accessibilityElement(children: .contain)
        .task(id: photo?.photo) {
            here = nil
            guard let photo = photo?.photo, let found = await model.people?.here(photo), !Task.isCancelled else { return }
            here = found
        }
        .task(id: photo.map { [$0.photo, "\(model.savedCopies.contains($0.photo))"] }) {
            mayEdit = nil
            guard let photo = photo?.photo else { return }
            let answer = await model.mayEdit(photo)
            if !Task.isCancelled { mayEdit = answer }
        }
        .alert(
            warning?.photos.count == 1 ? Text("You’ve edited this one yourself") : Text("You’ve edited some of these yourself"),
            isPresented: Binding { warning != nil } set: { if !$0 { warning = nil } }, presenting: warning
        ) { warning in
            Button("Keep it") {
                Task {
                    await model.markWarned(warning.photos)
                    await warning.goOn()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("He works on top of your edit, but you can’t get that edit back afterwards. “Revert to Original” in Photos goes all the way back to the camera’s photo.")
        }
        .onChange(of: model.people?.isAsking) { Task { words = await model.found(suggestion) } }   // someone may have a name now
        .onDisappear { model.people?.leavePhoto() }
        .accessibilityAction(.escape) { Task { await model.close() } }
        .closeUp(of: $closeUp, model: model)
        .onChange(of: photo?.photo) { dragged = nil }
        .task(id: model.today) {
            words = await model.found(suggestion)
            if isSeries { dates = await model.dates(of: suggestion) }
        }
    }

    private var named: [Acquaintances.Named] { here.flatMap { model.people?.named(in: $0) } ?? [] }
    private var strangers: [Acquaintances.Stranger] { here.flatMap { model.people?.strangers(in: $0) } ?? [] }
    private var hasNames: Bool { !named.isEmpty || !strangers.isEmpty }

    private var note: Text {
        if !model.failedCopies.isEmpty { return Text("Not all are saved yet. He’ll try again.") }
        if model.saving == .copy { return Text("Your original stays as it was.") }
        switch mayEdit {
        case .no: return Text("He may not change this one, so he saves a copy.")
        case .overUsersEdit: return Text("You’ve edited this one yourself. He works on top of that.")
        case .isOverUsersEdit: return Text("If you bin it now, your own edit goes too.")
        case .yes, nil: break
        }
        return isSeries ? Text("He edits the originals when you’re done here.") : Text("He edits the original. You can always get it back.")
    }

    private var name: String {
        guard isSeries else { return Self.name(of: nil, words: words?.title) }
        // Often they are all from the same day, so the time is what tells them apart.
        return Self.name(of: verdicts.current + 1, words: photo.flatMap { dates[$0.photo] }?.formatted(date: .long, time: .shortened) ?? words?.title)
    }

    /// What VoiceOver calls the photo on screen: its number and date in a series, and otherwise what Dodge said about the find.
    static func name(of number: Int?, words: String?) -> String {
        let parts = [number.map { String(localized: "Photo \($0)") }, words].compactMap { $0 }
        return parts.isEmpty ? String(localized: "Before and after") : parts.joined(separator: ": ")
    }

    private func judge(keep isKept: Bool) {
        let answer: @MainActor () async -> Void = {
            await model.judge(keep: isKept)
            // VoiceOver stays on the button, so it has to be told that there is another photo.
            if !verdicts.isDone { AccessibilityNotification.Announcement(name).post() }
        }
        if isKept, let photo { keep([photo.photo], answer) } else { Task { await answer() } }
    }

    /// Warns first if the user has edited any of them. Their edit can't be brought back.
    private func keep(_ photos: [String], _ goOn: @escaping @MainActor () async -> Void) {
        guard model.saving == .edit else {
            Task { await goOn() }
            return
        }
        // No other answer can be given in the meantime, or this one would end up on another photo.
        guard !isChecking else { return }
        isChecking = true
        Task {
            let edited = await model.overUsersEdit(photos)
            if edited.isEmpty { await goOn() } else { warning = Warning(photos: edited, goOn: goOn) }
            isChecking = false
        }
    }

    private struct Warning {
        var photos: Set<String>
        var goOn: @MainActor () async -> Void
    }

    /// A short series fills the width. A long one runs off the edge, and follows the photo on screen.
    private var film: some View {
        Group {
            if verdicts.photos.count <= 7 {
                HStack(spacing: 7) { frames }
            } else {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 7) { frames }
                    }
                    .scrollIndicators(.hidden)
                    .modifier(RunsOffTheEdge())
                    .onChange(of: verdicts.current, initial: true) { _, current in
                        withAnimation(reduceMotion ? nil : .default) { reader.scrollTo(verdicts.photos[current], anchor: .center) }
                    }
                }
            }
        }
        .frame(height: 58)
        .padding(.vertical, 20)
        .background { FilmBehind() }
    }

    private var frames: some View {
        ForEach(Array(verdicts.photos.enumerated()), id: \.element) { index, photo in
            Button { model.show(index) } label: {
                FrameView(photo: photo, suggestion: suggestion, model: model)
                    .opacity(verdicts.isKept(photo) == false ? 0.35 : 1)
                    .overlay(alignment: .bottomTrailing) { mark(photo).padding(3) }
                    .overlay {
                        if index == verdicts.current { RoundedRectangle(cornerRadius: 6).stroke(Color.sunny, lineWidth: 4) }
                    }
            }
            .buttonStyle(.plain)
            .frame(width: verdicts.photos.count <= 7 ? nil : 48)
            .accessibilityLabel(label(index + 1, photo))
            .accessibilityAddTraits(index == verdicts.current ? .isSelected : [])
        }
    }

    private func label(_ number: Int, _ photo: String) -> Text {
        switch verdicts.isKept(photo) {
        case true where model.savedCopies.contains(photo): Text("Photo \(number), kept")
        case true where model.failedCopies.contains(photo): Text("Photo \(number), not saved yet")
        case true where model.saving == .edit: Text("Photo \(number), saved when you’re done")
        case true: Text("Photo \(number), being saved")
        case false: Text("Photo \(number), binned")
        default: Text("Photo \(number)")
        }
    }

    /// The check mark only shows once the copy is in the photo library.
    private func symbol(_ photo: String, isKept: Bool) -> String {
        if !isKept { return "xmark" }
        if model.savedCopies.contains(photo) { return "checkmark" }
        return model.failedCopies.contains(photo) ? "exclamationmark" : "ellipsis"
    }

    @ViewBuilder private func mark(_ photo: String) -> some View {
        if let isKept = verdicts.isKept(photo) {
            Image(systemName: symbol(photo, isKept: isKept))
                .font(.system(size: 11, weight: .black))
                .foregroundStyle(Color.ink)
                .frame(width: 22, height: 22)
                .background(isKept ? Color.sunny : .white, in: .circle)
                .overlay { Circle().strokeBorder(Color.ink, lineWidth: 2) }
        }
    }
}

/// Everyone he knows in the photo, each with a button to say that it isn't them. It can be undone for as long as the photo is there.
/// Then those he would like to know.
private struct NamesInPhoto: View {
    let named: [Acquaintances.Named]
    let strangers: [Acquaintances.Stranger]
    let people: PeopleModel
    let hasChanged: () async -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(named, id: \.sighting) { one in
                    Button {
                        Task {
                            await people.correct(one)
                            await hasChanged()
                        }
                    } label: {
                        label(
                            one.sighting, one.isCorrected ? Text("Not \(one.someone.name). Undo") : Text("That isn’t \(one.someone.name)"),
                            fill: one.isCorrected ? .sunny : .white
                        )
                    }
                }
                ForEach(strangers, id: \.sighting) { one in
                    Button { people.ask(about: one) } label: {
                        label(one.sighting, one.likely.count == 1 ? Text("Is it \(one.likely[0].name)?") : Text("Who is this?"), fill: .sunny)
                    }
                }
            }
            .buttonStyle(.plain)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }

    /// With the face, because two in a photo can have been given the same name.
    private func label(_ face: String, _ text: Text, fill: Color) -> some View {
        HStack(spacing: 8) {
            Portrait(face: face, side: 36, edge: 2, people: people)
            text
        }
        .font(.small)
        .lineLimit(1)
        .foregroundStyle(Color.ink)
        .padding(.leading, 6)
        .padding(.trailing, 14)
        .frame(minHeight: 48)
        .background(fill, in: .capsule)
        .contentShape(.capsule)
    }
}

/// Dodge stands on the photo and looks at the handle.
private struct DodgeOnTop: ViewModifier {
    let gaze: Double
    let hasFilm: Bool
    @Environment(\.stage) private var stage
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = 120

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topTrailing) {
                ZStack {
                    // With very large text the title needs the room. Beside the photo he stands on the buttons.
                    if !textSize.isAccessibilitySize, !stage.isBeside {
                        Dodge(mood: .idle, gaze: gaze, hasFilm: hasFilm).frame(height: min(height, 150))
                    }
                }
                .alignmentGuide(.top) { $0[.bottom] - 6 }
            }
            .padding(.top, stage.isBeside ? 0 : 24)
    }
}

/// Where the photo has all the height, he stands on what is first below the title.
private struct DodgeOnButtons: View {
    let gaze: Double
    let hasFilm: Bool
    @Environment(\.stage) private var stage

    var body: some View {
        if stage.isBeside {
            Dodge(mood: .idle, gaze: gaze, hasFilm: hasFilm)
                .frame(height: min(max(stage.size.height * 0.18, 100), 190))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.bottom, -18)
        }
    }
}

/// The film of a series runs off both sides, but never in over a photo beside it.
private struct FilmBehind: View {
    @Environment(\.stage) private var stage

    var body: some View {
        let overhang = stage.overhang(past: min(stage.size.width - 2 * StagePlan.margin, StagePlan.column))
        FilmBase()
            .padding(.leading, stage.isBeside ? -60 : -overhang)
            .padding(.trailing, stage.isBeside ? -12 : -overhang)
    }
}

private struct RunsOffTheEdge: ViewModifier {
    @Environment(\.stage) private var stage
    func body(content: Content) -> some View { content.scrollClipDisabled(!stage.isBeside) }
}

/// The original on the left of the handle and the developed photo on the right. It opens on the developed photo. A tap opens the photo on the whole screen.
private struct Compare: View {
    let photo: String
    let recipe: Recipe
    let suggestion: Suggestion
    let model: DarkroomModel
    let isSeries: Bool
    let hasNames: Bool
    /// For VoiceOver.
    let name: String
    @Binding var position: Double
    let open: (CloseUp.Photo) -> Void
    @Environment(\.stage) private var stage
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.displayScale) private var displayScale
    @State private var before: CGImage?
    @State private var after: CGImage?
    /// Drawn again from the original, where the space needs more than the previews have.
    @State private var sharpBefore: CGImage?
    @State private var sharpAfter: CGImage?
    @State private var space = CGSize.zero
    private var isShort: Bool { after?.isShort(of: space, scale: displayScale) ?? false }

    var body: some View {
        GeometryReader { space in
            let size = space.size
            ZStack(alignment: .topLeading) {
                Color.ink
                BeforeAndAfter(before: sharpBefore ?? before, after: sharpAfter ?? after, position: position)
                if before != nil { handle(in: size) }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 6).onChanged { position = min(max($0.location.x / size.width, 0), 1) })
            .onTapGesture(perform: openCloseUp)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
        .aspectRatio(shape, contentMode: .fit)
        .frame(maxWidth: maxWidth)
        .overlay(alignment: .top) {
            // One above the other on a photo too narrow for both.
            ViewThatFits(in: .horizontal) {
                HStack { beforeTag; Spacer(); afterTag }
                VStack(spacing: 6) {
                    beforeTag.frame(maxWidth: .infinity, alignment: .leading)
                    afterTag.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(12)
        }
        .clipShape(.rect(cornerRadius: 18))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.ink, lineWidth: 4) }
        .accessibilityRepresentation {
            Slider(value: $position, in: 0...1) { Text(name) }
                .accessibilityValue(shownPart)
                .accessibilityHint(Text("Compare before and after"))
                .accessibilityInputLabels([Text("Compare before and after")])
        }
        .accessibilityAction(named: Text("See it on the whole screen"), openCloseUp)
        .task(id: recipe.crop) {
            after = await model.after(photo, in: suggestion, side: Darkroom.previewSide)
            if before == nil { before = await model.before(photo) }
        }
        .task(id: Sharpening(isWanted: isShort, crop: recipe.crop)) {
            sharpAfter = nil
            // One at a time, because each takes a lot of memory.
            guard isShort, let sharper = await model.sharper(photo, in: suggestion), !Task.isCancelled else { return }
            sharpAfter = sharper
            if sharpBefore == nil { sharpBefore = await model.before(photo, side: Darkroom.closeUpSide) }
        }
    }

    private struct Sharpening: Equatable {
        var isWanted: Bool
        var crop: Crop?
    }

    /// Which of the two is on screen, or how much there is of the original.
    private var shownPart: Text {
        switch position {
        case ..<0.01: Text("After")
        case 0.99...: Text("Before")
        default: Text(verbatim: position.formatted(.percent.precision(.fractionLength(0))))
        }
    }

    private func openCloseUp() {
        guard let after = sharpAfter ?? after else { return }
        open(CloseUp.Photo(id: photo, suggestion: suggestion, before: sharpBefore ?? before, after: after))
    }

    /// An upright photo leaves room for the title, the buttons and the film of a series. With very large text the screen scrolls anyway,
    /// and on a Mac, or beside the words, the photo already gets no more than the height that is left.
    private var maxWidth: CGFloat? {
        #if os(macOS)
        return nil
        #else
        return textSize.isAccessibilitySize || stage.isBeside ? nil : max(stage.size.height - (isSeries ? 424 : 260) - (hasNames ? 60 : 0), 220) * shape
        #endif
    }

    /// The developed photo's, which a crop leaves as it was.
    private var shape: Double {
        guard let picture = after ?? before else { return 4 / 3 }
        return picture.shape
    }

    /// The button stays inside the photo at either end, so it can be seen that there is something to drag.
    private func handle(in size: CGSize) -> some View {
        ZStack {
            Rectangle().fill(.white).frame(width: 4).position(x: size.width * position, y: size.height / 2)
            Image(systemName: "chevron.left.chevron.right")
                .font(.system(size: 16, weight: .black))
                .foregroundStyle(Color.ink)
                .frame(width: 48, height: 48)
                .background(Color.sunny, in: .circle)
                .overlay { Circle().strokeBorder(Color.ink, lineWidth: 4) }
                .position(x: min(max(size.width * position, 34), size.width - 34), y: size.height / 2)
        }
    }

    private var beforeTag: some View { tag("Before", fill: .ink, text: .white).opacity(position > 0.25 ? 1 : 0) }
    private var afterTag: some View { tag("After", fill: .white, text: .ink).opacity(position < 0.75 ? 1 : 0) }

    private func tag(_ name: LocalizedStringResource, fill: Color, text: Color) -> some View {
        Text(name).font(.tag).lineLimit(1).fixedSize().padding(.horizontal, 10).padding(.vertical, 4)
            .background(fill, in: .rect(cornerRadius: 8)).foregroundStyle(text)
    }
}

/// The developed photo fills the frame, just as it is saved. All of the original covers it from the left as far as `position`,
/// so it can be seen how it leaned and what was cropped away. A crop keeps the shape, so both fit.
struct BeforeAndAfter: View {
    let before: CGImage?
    let after: CGImage?
    let position: Double

    var body: some View {
        GeometryReader { space in
            let size = space.size
            ZStack(alignment: .topLeading) {
                if let after { filling(size, with: after) }
                if let before {
                    filling(size, with: before)
                        .mask(alignment: .leading) { Rectangle().frame(width: size.width * position) }
                }
            }
        }
    }

    private func filling(_ size: CGSize, with image: CGImage) -> some View {
        Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill().frame(width: size.width, height: size.height).clipped()
    }
}

extension CGImage {
    /// Width divided by height.
    var shape: CGFloat { CGFloat(width) / CGFloat(height) }

    /// Whether it has too few pixels for the space it fills. A little less can't be seen, and drawing it again from the original takes a while.
    func isShort(of space: CGSize, scale: CGFloat) -> Bool {
        max(space.width, space.height) * scale > CGFloat(max(width, height)) * 1.15
    }
}
