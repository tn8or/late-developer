import Rules
import SwiftUI

/// Before and after, one photo at a time, with the whole series below.
struct LookScreen: View {
    let suggestion: Suggestion
    let model: DarkroomModel
    @State private var position = 0.5
    @State private var closeUp: CloseUp.Photo?
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var dodgeHeight: CGFloat = 120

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
                VStack(alignment: .leading, spacing: 12) {
                    Compare(photo: photo.photo, recipe: recipe, suggestion: suggestion, model: model, position: $position) { closeUp = $0 } toggleCrop: {
                        Task { await model.toggleCrop(of: photo) }
                    }
                        .id(photo.photo)
                        .overlay(alignment: .topTrailing) {
                            ZStack {
                                // With very large text the title needs the room.
                                if !textSize.isAccessibilitySize {
                                    Dodge(mood: .idle, gaze: position * 2 - 1, hasFilm: !isSeries).frame(height: min(dodgeHeight, 150))
                                }
                            }
                            .alignmentGuide(.top) { $0[.bottom] - 6 }
                        }
                        .frame(maxWidth: .infinity)
                    Text(Caption.done(recipe, turn: Caption.turn(of: photo.photo, in: suggestion, among: model.suggestions), in: .current)).font(.reading)
                }
                .padding(.top, 24)
            }
        } actions: {
            if isSeries { film }
            HStack(spacing: 12) {
                Button("Bin it") { answer { await model.judge(keep: false) } }
                    .buttonStyle(BigButton(fill: .white, text: .ink))
                    .keyboardShortcut(.delete, modifiers: [])
                Button("Keep it") { answer { await model.judge(keep: true) } }
                    .buttonStyle(BigButton(fill: .sunny, text: .ink))
                    .keyboardShortcut(.return, modifiers: [])
            }
            .disabled(model.isCropping)
            if isSeries {
                Button { answer { await model.keepTheRest() } } label: {
                    verdicts.undecided == verdicts.photos.count
                        ? Text("Keep all \(Caption.number(verdicts.photos.count, in: .current).lowercased())") : Text("Keep the rest")
                }
                .buttonStyle(TextButton())
                .disabled(model.isCropping)
            }
            Text("Your original stays as it was.").font(.small).frame(maxWidth: .infinity)
        }
        .overlay(alignment: .topLeading) {
            CornerButton(title: "Back", symbol: "chevron.left") { Task { await model.close() } }
                .foregroundStyle(.white)
                .padding(.leading, 8)
        }
        .closeUp(of: $closeUp, model: model)
    }

    private func answer(_ action: @escaping () async -> Void) {
        Task {
            await action()
            position = 0.5
        }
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
                    .scrollClipDisabled()
                    .onChange(of: verdicts.current, initial: true) { _, current in
                        withAnimation { reader.scrollTo(verdicts.photos[current], anchor: .center) }
                    }
                }
            }
        }
        .frame(height: 58)
        .padding(.vertical, 20)
        .background { FilmBase().padding(.horizontal, -60) }
    }

    private var frames: some View {
        ForEach(Array(verdicts.photos.enumerated()), id: \.element) { index, photo in
            Button { model.show(index) } label: {
                FrameView(photo: photo, suggestion: suggestion, model: model)
                    .opacity(verdicts.isKept(photo) == false ? 0.35 : 1)
                    .overlay(alignment: .bottomTrailing) { mark(verdicts.isKept(photo)).padding(3) }
                    .overlay {
                        if index == verdicts.current { RoundedRectangle(cornerRadius: 6).stroke(Color.sunny, lineWidth: 4) }
                    }
            }
            .buttonStyle(.plain)
            .frame(width: verdicts.photos.count <= 7 ? nil : 48)
            .accessibilityLabel(label(index + 1, verdicts.isKept(photo)))
            .accessibilityAddTraits(index == verdicts.current ? .isSelected : [])
        }
    }

    private func label(_ number: Int, _ isKept: Bool?) -> Text {
        switch isKept {
        case true: Text("Photo \(number), kept")
        case false: Text("Photo \(number), binned")
        default: Text("Photo \(number)")
        }
    }

    @ViewBuilder private func mark(_ isKept: Bool?) -> some View {
        if let isKept {
            Image(systemName: isKept ? "checkmark" : "xmark")
                .font(.system(size: 11, weight: .black))
                .foregroundStyle(Color.ink)
                .frame(width: 22, height: 22)
                .background(isKept ? Color.sunny : .white, in: .circle)
                .overlay { Circle().strokeBorder(Color.ink, lineWidth: 2) }
        }
    }
}

/// The original on the left of the handle and the developed photo on the right. A tap opens the photo on the whole screen.
private struct Compare: View {
    let photo: String
    let recipe: Recipe
    let suggestion: Suggestion
    let model: DarkroomModel
    @Binding var position: Double
    let open: (CloseUp.Photo) -> Void
    let toggleCrop: () -> Void
    @Environment(\.stageHeight) private var stageHeight
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var before: CGImage?
    @State private var after: CGImage?
    /// Belongs to the picture on screen, which changes a moment later than the recipe.
    @State private var crop = Crop.whole

    var body: some View {
        GeometryReader { space in
            let size = space.size
            ZStack(alignment: .topLeading) {
                Color.ink
                BeforeAndAfter(before: before, after: after, crop: crop, position: position)
                if before != nil { handle.position(x: size.width * position, y: size.height / 2) }
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 6).onChanged { position = min(max($0.location.x / size.width, 0), 1) })
            .onTapGesture(perform: openCloseUp)
        }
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
            Slider(value: $position, in: 0...1) { Text("Compare before and after") }
        }
        .accessibilityAction(named: Text("See it on the whole screen"), openCloseUp)
        .overlay(alignment: .bottomLeading) { cropButton.padding(12) }
        .task(id: recipe.crop) {
            after = await model.after(photo, in: suggestion, side: 2_048)
            crop = recipe.crop ?? .whole
            if before == nil { before = await model.before(photo) }
        }
    }

    /// Before shows the same part as After when the photo was only cropped, so the map is what tells how much went.
    @ViewBuilder private var cropButton: some View {
        if recipe.crop != nil || model.undoneCrops[photo] != nil {
            Button(action: toggleCrop) {
                VStack(spacing: 4) {
                    if let before {
                        let shape = Double(before.width) / Double(before.height), width = min(84, 80 * shape)
                        CropMap(whole: before, crop: recipe.crop).frame(width: width, height: width / shape)
                    }
                    recipe.crop != nil ? Text("Undo crop") : Text("Crop again")
                }
                .fixedSize()
            }
            .buttonStyle(TagButton())
            .disabled(model.isCropping)
        }
    }

    private func openCloseUp() {
        guard let after else { return }
        open(CloseUp.Photo(id: photo, suggestion: suggestion, before: before, after: after, crop: crop))
    }

    /// An upright photo leaves room for the title, the film and the buttons. With very large text the screen scrolls anyway,
    /// and on a Mac the photo already gets no more than the height that is left.
    private var maxWidth: CGFloat? {
        #if os(macOS)
        return nil
        #else
        return textSize.isAccessibilitySize ? nil : CGFloat(max(stageHeight - 460, 220) * shape)
        #endif
    }

    /// The developed photo's, which a crop leaves as it was.
    private var shape: Double {
        guard let picture = after ?? before else { return 4 / 3 }
        return Double(picture.width) / Double(picture.height)
    }

    private var handle: some View {
        ZStack {
            Rectangle().fill(.white).frame(width: 4)
            Image(systemName: "chevron.left.chevron.right")
                .font(.system(size: 16, weight: .black))
                .foregroundStyle(Color.ink)
                .frame(width: 48, height: 48)
                .background(Color.sunny, in: .circle)
                .overlay { Circle().strokeBorder(Color.ink, lineWidth: 4) }
        }
    }

    private var beforeTag: some View { tag("Before", fill: .ink, text: .white).opacity(position > 0.25 ? 1 : 0) }
    private var afterTag: some View { tag("After", fill: .white, text: .ink).opacity(position < 0.75 ? 1 : 0) }

    private func tag(_ name: LocalizedStringResource, fill: Color, text: Color) -> some View {
        Text(name).font(.tag).lineLimit(1).fixedSize().padding(.horizontal, 10).padding(.vertical, 4)
            .background(fill, in: .rect(cornerRadius: 8)).foregroundStyle(text)
    }
}

/// The developed photo fills the frame, just as it is saved. The original covers it from the left as far as `position`:
/// the same part of it, or all of it if the photo was turned, so it can be seen how it leaned.
struct BeforeAndAfter: View {
    let before: CGImage?
    let after: CGImage?
    let crop: Crop
    let position: Double

    var body: some View {
        GeometryReader { space in
            let size = space.size, part = crop.toCompare
            let whole = CGSize(width: size.width / part.width, height: size.height / part.height)
            ZStack(alignment: .topLeading) {
                if let after { filling(size, with: after) }
                if let before {
                    filling(whole, with: before)
                        .offset(x: -part.x * whole.width, y: -part.y * whole.height)
                        .frame(width: size.width, height: size.height, alignment: .topLeading)
                        .mask(alignment: .leading) { Rectangle().frame(width: size.width * position) }
                }
            }
        }
    }

    private func filling(_ size: CGSize, with image: CGImage) -> some View {
        Image(decorative: image, scale: 1).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
    }
}

/// The whole photo, darkened outside a frame around what was kept.
struct CropMap: View {
    let whole: CGImage
    let crop: Crop?

    var body: some View {
        Image(decorative: whole, scale: 1).resizable().interpolation(.high)
            .overlay {
                if let crop {
                    Canvas { context, size in
                        // The photo was turned, so seen from the photo the frame turns the other way.
                        context.translateBy(x: size.width / 2, y: size.height / 2)
                        context.rotate(by: .degrees(-crop.angle))
                        let frame = CGRect(
                            x: (crop.x - 0.5) * size.width, y: (crop.y - 0.5) * size.height,
                            width: crop.width * size.width, height: crop.height * size.height
                        )
                        var outside = Path(CGRect(x: -1.5 * size.width, y: -1.5 * size.height, width: 3 * size.width, height: 3 * size.height))
                        outside.addRect(frame)
                        context.fill(outside, with: .color(.ink.opacity(0.6)), style: FillStyle(eoFill: true))
                        context.stroke(Path(frame), with: .color(.sunny), lineWidth: 2)
                    }
                }
            }
            .clipped()
    }
}

extension Crop {
    /// The part of the original to show beside the developed photo.
    var toCompare: Crop { angle == 0 ? self : .whole }

    /// Shares its pixels with the original, so it takes no more memory.
    func partToCompare(of original: CGImage) -> CGImage {
        let part = toCompare, width = Double(original.width), height = Double(original.height)
        guard part != .whole else { return original }
        return original.cropping(to: CGRect(
            x: (part.x * width).rounded(), y: (part.y * height).rounded(),
            width: (part.width * width).rounded(), height: (part.height * height).rounded()
        )) ?? original
    }
}
