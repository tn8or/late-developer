import Rules
import SwiftUI

/// As high as this on a phone, and larger where there is room.
struct BigDodge: View {
    var mood: Dodge.Mood
    var height: CGFloat
    var hasFilm = true
    @Environment(\.stage) private var stage

    var body: some View { Dodge(mood: mood, hasFilm: hasFilm).frame(maxHeight: height * stage.scale) }
}

struct WelcomeScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .hello, title: Text("Your photos, developed while you were busy."),
              line: Text("This is Dodge. He looks for photos you’d forgotten about and develops a copy.")) {
            BigDodge(mood: .idle, height: 320)
        } actions: {
            Text(Here.itAllHappens).font(.small)
            Button("Let him look") { Task { await model.ask() } }.buttonStyle(BigButton())
        }
    }
}

struct RefusedScreen: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Stage(room: .hello, title: Text("He can’t see your photos."), line: Text(Here.letHimIn)) {
            BigDodge(mood: .shrug, height: 320)
        } actions: {
            Button("Open Settings") {
                if let settings = Here.settings { openURL(settings) }
            }
            .buttonStyle(BigButton())
        }
    }
}

struct WorkingScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .darkroom, title: Text("Don’t open the door."), line: line) {
            Tray()
        } actions: {
            if model.mayAskToNotify { TellMeButton(model: model) }
            Text(Here.leaveHimToIt)
                .font(.small)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }

    private var line: Text {
        let progress = model.progress
        if progress.isThrough, progress.inCloud > 0 {
            return Text("He’s seen all \(progress.looked.formatted()) photos that are here. \(progress.inCloud.formatted()) are only in iCloud.")
        }
        return progress.looked < progress.photos
            ? Text("He’s been through \(progress.looked.formatted()) of \(progress.photos.formatted()) photos.")
            : Text("Ready when it’s ready.")
    }
}

/// A photo that was shared to the app is on its way.
struct TakingScreen: View {
    var body: some View {
        Stage(room: .darkroom, title: Text("In the tray."), line: Text("Yours jumped the queue.")) { Tray() } actions: {}
    }
}

struct UnreadableScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .hello, title: Text("He can’t make that out."), line: Text("It doesn’t open as a photo. Try another one.")) {
            BigDodge(mood: .shrug, height: 320)
        } actions: {
            Button("Never mind") { model.dismissUnreadable() }.buttonStyle(BigButton())
        }
    }
}

struct NothingScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .quiet, title: Text("Nothing worth waking you for."), line: Text(Here.anotherGo)) {
            BigDodge(mood: .asleep, height: 360)
        } actions: {
            if model.mayAskToNotify { TellMeButton(model: model) }
        }
    }
}

/// The next find is ready, but its time hasn't come. It hangs on the line and slowly clears up.
struct DryingScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .quiet, title: Text("The next one is hanging up to dry."), line: mood, mayStandBeside: false) {
            VStack(spacing: 8) {
                DryingLine(model: model).padding(.horizontal, -24)
                BigDodge(mood: .asleep, height: 300)
            }
        } actions: {
            if model.mayAskToNotify { TellMeButton(model: model) }
        }
        .task {
            // They clear up while someone looks, and the first one is taken down when its time comes.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await model.refresh()
            }
        }
    }
}

private extension DryingScreen {
    var mood: Text {
        switch model.mood {
        case .ordinary: Text("He won’t be rushed.")
        case .lazy: Text("He can’t be bothered today. New photos would cheer him up.")
        case .good: Text("He’s in a good mood. It won’t be long.")
        case .film: Text("You’ve filled a roll of film. It won’t be long.")
        }
    }
}

/// The next few finds on a sagging line, the next one first and the clearest.
private struct DryingLine: View {
    let model: DarkroomModel
    @Environment(\.stage) private var stage

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(Array(model.line.enumerated()), id: \.element.suggestion.id) { place, hanging in
                DryingPrint(hanging: hanging, model: model)
                    .frame(maxWidth: 124 * stage.scale)
                    .rotationEffect(.degrees([-3, 2, -2][place % 3]), anchor: .top)
                    // The line hangs lowest in the middle.
                    .padding(.top, model.line.count == 3 && place != 1 ? 0 : 6)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .frame(maxWidth: .infinity)
        .background(alignment: .top) {
            // One curve from side to side, also in a window that is wider than the photos have room for.
            Sag().stroke(Color.ink, lineWidth: 4).frame(width: stage.size.width, height: 22)
        }
        .accessibilityHidden(true)
    }

    private struct Sag: Shape {
        func path(in rect: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: rect.minX, y: rect.minY))
                $0.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.midX, y: rect.maxY * 2))
            }
        }
    }
}

/// A print that isn't ready to be looked at.
private struct DryingPrint: View {
    let hanging: DarkroomTime.Hanging
    let model: DarkroomModel
    @Environment(\.stage) private var stage
    @State private var image: CGImage?

    private var side: Int { stage.scale > 1 ? 800 : 400 }
    /// Most of it comes at the end, so the find isn't given away.
    private var murk: Double { 1 - hanging.clarity * hanging.clarity }

    var body: some View {
        Color.ink
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { space in
                    if let image {
                        Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill()
                            .frame(width: space.size.width, height: space.size.height)
                            .blur(radius: space.size.width * 0.16 * murk, opaque: true)
                            .overlay(Color.ink.opacity(0.9 * murk))
                    }
                }
            }
            .clipped()
            .padding([.horizontal, .top], 7)
            .padding(.bottom, 20)
            .background(.white)
            .border(Color.ink, width: 4)
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xFF5A43)).strokeBorder(Color.ink, lineWidth: 3)
                    .frame(width: 12, height: 28).offset(y: -12)
            }
            .task(id: [hanging.suggestion.id, "\(side)"]) {
                guard let photo = hanging.suggestion.photos.first(where: { $0.recipe != nil })?.photo else { return }
                image = await model.after(photo, in: hanging.suggestion, side: side)
            }
    }
}

private struct TellMeButton: View {
    let model: DarkroomModel

    var body: some View {
        Button("Tell me when there’s one") { Task { await model.askToNotify() } }.buttonStyle(TextButton())
    }
}

/// Dodge bent over a print in the tray, under the red lamp.
private struct Tray: View {
    @State private var isTilted = false
    @Environment(\.stage) private var stage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let scale = stage.scale
        VStack(spacing: -34 * scale) {
            BigDodge(mood: .working, height: 290)
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.paper)
                .strokeBorder(Color.ink, lineWidth: 5)
                .overlay { RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xD9A79B)).padding(11) }
                .overlay { Rectangle().fill(.white).padding(4).background(Color.ink.opacity(0.2)).frame(width: 118 * scale, height: 70 * scale) }
                .frame(width: 260 * scale, height: 112 * scale)
                .rotationEffect(.degrees(isTilted ? 1.8 : reduceMotion ? 0 : -1.8))
        }
        .colorMultiply(Color(hex: 0xF0383F))
        .accessibilityHidden(true)
        .onAppear {
            if !reduceMotion {
                withAnimation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true)) { isTilted = true }
            }
        }
    }
}

/// Something is ready.
struct FoundScreen: View {
    let suggestion: Suggestion
    let model: DarkroomModel
    @State var words: Found?

    private var photos: [String] { suggestion.photos.filter { $0.recipe != nil }.map(\.photo) }

    var body: some View {
        Stage(room: .found, title: Text(words?.title ?? " "), line: suggestion.kind.isSeries ? Text(words?.line ?? " ") : nil, mayStandBeside: photos.count == 1) {
            if photos.count == 1 { FoundPrint(photo: photos[0], suggestion: suggestion, model: model, look: look) }
            else { FoundStrips(photos: photos, suggestion: suggestion, model: model, look: look) }
        } actions: {
            Button("Have a look", action: look).buttonStyle(BigButton(text: .sunny))
        }
        .task(id: model.today) {
            guard let found = await model.found(suggestion), found != words else { return }
            words = found
            // Only now is there a headline for VoiceOver to read.
            AccessibilityNotification.ScreenChanged().post()
        }
    }

    private func look() { Task { await model.open(suggestion) } }
}

private struct FoundPrint: View {
    let photo: String
    let suggestion: Suggestion
    let model: DarkroomModel
    let look: () -> Void
    @Environment(\.stage) private var stage

    /// An upright photo would look small on an upright iPad, which has height to spare.
    private var taller: CGFloat { stage.isBeside ? 1 : min(stage.scale, 1.3) }

    var body: some View {
        VStack(spacing: -24 * stage.scale) {
            PrintView(photo: photo, suggestion: suggestion, model: model)
                .frame(maxHeight: 336 * stage.scale * taller)
                .onTapGesture(perform: look)
                .rotationEffect(.degrees(-3))
                .frame(maxWidth: .infinity, alignment: .leading)
            BigDodge(mood: .ready, height: 210).frame(maxWidth: .infinity, alignment: .trailing)
        }
        // Or they would stand far apart in a wide window.
        .frame(maxWidth: 472 * stage.scale)
    }
}

private struct FoundStrips: View {
    let photos: [String]
    let suggestion: Suggestion
    let model: DarkroomModel
    let look: () -> Void

    var body: some View {
        // A few from all of a long series, as the strips have room for no more.
        let some = photos.count <= 10 ? photos : (0..<10).map { photos[$0 * (photos.count - 1) / 9] }
        let half = (some.count + 1) / 2
        VStack(spacing: -10) {
            FilmStrip(photos: Array(some[..<half]), suggestion: suggestion, model: model, look: look).rotationEffect(.degrees(-3))
            FilmStrip(photos: Array(some[half...]), suggestion: suggestion, model: model, look: look).rotationEffect(.degrees(2))
            BigDodge(mood: .ready, height: 250, hasFilm: false).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// One photo with a white border, hung up to dry.
private struct PrintView: View {
    let photo: String
    let suggestion: Suggestion
    let model: DarkroomModel
    @State private var image: CGImage?
    @State private var sharp: CGImage?
    @State private var space = CGSize.zero
    @Environment(\.stage) private var stage
    @Environment(\.displayScale) private var displayScale

    private var isShort: Bool { image?.isShort(of: space, scale: displayScale) ?? false }
    private var side: Int { stage.scale > 1 ? Darkroom.previewSide : 1_000 }

    var body: some View {
        Group {
            // The sharper one is cropped the same, so nothing moves.
            if let image {
                Image(decorative: sharp ?? image, scale: 1).resizable().interpolation(.high).aspectRatio(image.shape, contentMode: .fit)
            } else {
                Color.ink.opacity(0.15).aspectRatio(4 / 3, contentMode: .fit)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
        .padding([.horizontal, .top], 12)
        .padding(.bottom, 32)
        .background(.white)
        .border(Color.ink, width: 4)
        .overlay(alignment: .top) {
            HStack {
                peg
                Spacer()
                peg
            }
            .padding(.horizontal, 30)
            .offset(y: -16)
        }
        .padding(.top, 16)
        .accessibilityHidden(true)
        .task(id: side) { image = await model.after(photo, in: suggestion, side: side) }
        .task(id: isShort) { if isShort, side == Darkroom.previewSide, sharp == nil { sharp = await model.sharper(photo, in: suggestion) } }
    }

    private var peg: some View {
        RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xFF5A43)).strokeBorder(Color.ink, lineWidth: 3).frame(width: 14, height: 34)
    }
}

/// A length of film that runs off both sides of the screen.
struct FilmStrip: View {
    let photos: [String]
    let suggestion: Suggestion
    let model: DarkroomModel
    let look: () -> Void
    @Environment(\.stage) private var stage

    /// How far the film goes on past its photos on each side. A tap there counts too.
    private var overhang: CGFloat { stage.overhang(past: min(stage.size.width, stage.width) - 2 * StagePlan.margin) }

    var body: some View {
        FilmRow(tallest: 100 * stage.scale) {
            ForEach(photos, id: \.self) { WholeFrame(photo: $0, suggestion: suggestion, model: model) }
        }
        .padding(.vertical, 20)
        .background { FilmBase().padding(.horizontal, -overhang) }
        .accessibilityHidden(true)
        .padding(.horizontal, overhang)
        .contentShape(.rect)
        .onTapGesture(perform: look)
        .padding(.horizontal, -overhang)
    }
}

/// Frames side by side, all the same height, each as wide as its photo needs. So nobody loses their head.
struct FilmRow: Layout {
    private static let gap: CGFloat = 8
    var tallest: CGFloat = 100

    /// As high as there is room for, but low enough for all the photos to fit in the width.
    static func height(shapes: [CGFloat], width: CGFloat, offered: CGFloat, tallest: CGFloat = 100) -> CGFloat {
        let room = width - gap * CGFloat(max(shapes.count - 1, 0))
        return min(max(room, 0) / max(shapes.reduce(0, +), 0.1), min(max(offered, 64), tallest))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: tallest)).width
        return CGSize(width: width, height: Self.height(shapes: shapes(subviews), width: width, offered: proposal.height ?? tallest, tallest: tallest))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let shapes = shapes(subviews)
        let widths = shapes.map { $0 * bounds.height }
        var x = bounds.midX - (widths.reduce(0, +) + Self.gap * CGFloat(max(widths.count - 1, 0))) / 2
        for (subview, width) in zip(subviews, widths) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + Self.gap
        }
    }

    /// Width divided by height.
    private func shapes(_ subviews: Subviews) -> [CGFloat] {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: .infinity, height: 100)).width / 100 }
    }
}

/// One frame of the film, in the shape of its photo.
private struct WholeFrame: View {
    let photo: String
    let suggestion: Suggestion
    let model: DarkroomModel
    @Environment(\.stage) private var stage
    @State private var image: CGImage?

    private var side: Int { stage.scale > 1 ? 800 : 400 }

    var body: some View {
        Color.ink
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high) } }
            .aspectRatio(image.map { CGFloat($0.width) / CGFloat($0.height) } ?? 4 / 3, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 6))
            .task(id: [photo, "\(side)"]) { image = await model.after(photo, in: suggestion, side: side) }
    }
}

/// Brown film with holes along both edges.
struct FilmBase: View {
    var body: some View {
        ZStack {
            Color.film
            VStack {
                holes
                Spacer()
                holes
            }
            .padding(.vertical, 7)
        }
        .overlay { Rectangle().strokeBorder(Color.ink, lineWidth: 4) }
    }

    private var holes: some View {
        Line().stroke(Color.paper, style: StrokeStyle(lineWidth: 7, dash: [9, 10])).frame(height: 7)
    }

    private struct Line: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.move(to: CGPoint(x: rect.minX, y: rect.midY)); $0.addLine(to: CGPoint(x: rect.maxX, y: rect.midY)) }
        }
    }
}

/// One frame of the film, filled by the photo.
struct FrameView: View {
    let photo: String
    let suggestion: Suggestion
    let model: DarkroomModel
    @State private var image: CGImage?

    var body: some View {
        Color.ink
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill() } }
            .clipShape(.rect(cornerRadius: 6))
            .task(id: photo) { image = await model.after(photo, in: suggestion, side: 300) }
    }
}
