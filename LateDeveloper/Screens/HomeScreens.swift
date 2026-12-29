import Rules
import SwiftUI

struct WelcomeScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .hello, title: Text("Your photos, developed while you were busy."),
              line: Text("This is Dodge. He looks for photos you’d forgotten about and develops a copy.")) {
            Dodge(mood: .idle).frame(maxHeight: 320)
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
            Dodge(mood: .shrug).frame(maxHeight: 320)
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
            Dodge(mood: .shrug).frame(maxHeight: 320)
        } actions: {
            Button("Never mind") { model.dismissUnreadable() }.buttonStyle(BigButton())
        }
    }
}

struct NothingScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .quiet, title: Text("Nothing worth waking you for."), line: Text(Here.anotherGo)) {
            Dodge(mood: .asleep).frame(maxHeight: 360)
        } actions: {
            if model.mayAskToNotify { TellMeButton(model: model) }
        }
    }
}

/// The next find is ready, but its time hasn't come. It hangs on the line and slowly clears up.
struct DryingScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .quiet, title: Text("The next one is hanging up to dry."), line: Text("He won’t be rushed.")) {
            VStack(spacing: 8) {
                DryingLine(model: model).padding(.horizontal, -24)
                Dodge(mood: .asleep).frame(maxHeight: 300)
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

/// The next few finds on a sagging line, the next one first and the clearest.
private struct DryingLine: View {
    let model: DarkroomModel
    @Environment(\.stageWidth) private var stageWidth

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ForEach(Array(model.line.enumerated()), id: \.element.suggestion.id) { place, hanging in
                DryingPrint(hanging: hanging, model: model)
                    .frame(maxWidth: 124)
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
            Sag().stroke(Color.ink, lineWidth: 4).frame(width: stageWidth, height: 22)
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
    @State private var image: CGImage?

    /// Most of it comes at the end, so the find isn't given away.
    private var murk: Double { 1 - hanging.clarity * hanging.clarity }

    var body: some View {
        Color.ink
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { space in
                    if let image {
                        Image(decorative: image, scale: 1).resizable().scaledToFill()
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
            .task(id: hanging.suggestion.id) {
                guard let photo = hanging.suggestion.photos.first(where: { $0.recipe != nil })?.photo else { return }
                image = await model.after(photo, in: hanging.suggestion, side: 400)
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: -34) {
            Dodge(mood: .working).frame(maxHeight: 290)
            RoundedRectangle(cornerRadius: 16)
                .fill(Color.paper)
                .strokeBorder(Color.ink, lineWidth: 5)
                .overlay { RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xD9A79B)).padding(11) }
                .overlay { Rectangle().fill(.white).padding(4).background(Color.ink.opacity(0.2)).frame(width: 118, height: 70) }
                .frame(width: 260, height: 112)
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
        Stage(room: .found, title: Text(words?.title ?? " "), line: suggestion.kind.isSeries ? Text(words?.line ?? " ") : nil) {
            if photos.count == 1 { print } else { strips }
        } actions: {
            Button("Have a look", action: look).buttonStyle(BigButton(text: .sunny))
        }
        .task {
            guard let found = await model.found(suggestion) else { return }
            words = found
            // Only now is there a headline for VoiceOver to read.
            AccessibilityNotification.ScreenChanged().post()
        }
    }

    private func look() { Task { await model.open(suggestion) } }

    private var print: some View {
        VStack(spacing: -24) {
            PrintView(photo: photos[0], suggestion: suggestion, model: model)
                .frame(maxHeight: 336)
                .onTapGesture(perform: look)
                .rotationEffect(.degrees(-3))
                .frame(maxWidth: .infinity, alignment: .leading)
            Dodge(mood: .ready).frame(maxHeight: 210).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var strips: some View {
        // A few from all of a long series, as the strips have room for no more.
        let some = photos.count <= 10 ? photos : (0..<10).map { photos[$0 * (photos.count - 1) / 9] }
        let half = (some.count + 1) / 2
        return VStack(spacing: -10) {
            FilmStrip(photos: Array(some[..<half]), suggestion: suggestion, model: model)
                .padding(.horizontal, overhang).contentShape(.rect).onTapGesture(perform: look).padding(.horizontal, -overhang).rotationEffect(.degrees(-3))
            FilmStrip(photos: Array(some[half...]), suggestion: suggestion, model: model)
                .padding(.horizontal, overhang).contentShape(.rect).onTapGesture(perform: look).padding(.horizontal, -overhang).rotationEffect(.degrees(2))
            Dodge(mood: .ready, hasFilm: false).frame(maxHeight: 250).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// One photo with a white border, hung up to dry.
private struct PrintView: View {
    let photo: String
    let suggestion: Suggestion
    let model: DarkroomModel
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                Color.ink.opacity(0.15).aspectRatio(4 / 3, contentMode: .fit)
            }
        }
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
        .task { image = await model.after(photo, in: suggestion, side: 1_000) }
    }

    private var peg: some View {
        RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0xFF5A43)).strokeBorder(Color.ink, lineWidth: 3).frame(width: 14, height: 34)
    }
}

/// How far the film goes on past its photos on each side. A tap there counts too.
private let overhang: CGFloat = 60

/// A length of film that runs off both sides of the screen.
struct FilmStrip: View {
    let photos: [String]
    let suggestion: Suggestion
    let model: DarkroomModel

    var body: some View {
        FilmRow {
            ForEach(photos, id: \.self) { WholeFrame(photo: $0, suggestion: suggestion, model: model) }
        }
        .padding(.vertical, 20)
        .background { FilmBase().padding(.horizontal, -overhang) }
        .accessibilityHidden(true)
    }
}

/// Frames side by side, all the same height, each as wide as its photo needs. So nobody loses their head.
struct FilmRow: Layout {
    private static let gap: CGFloat = 8

    /// As high as there is room for, but low enough for all the photos to fit in the width.
    static func height(shapes: [CGFloat], width: CGFloat, offered: CGFloat) -> CGFloat {
        let room = width - gap * CGFloat(max(shapes.count - 1, 0))
        return min(max(room, 0) / max(shapes.reduce(0, +), 0.1), min(max(offered, 64), 100))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 100)).width
        return CGSize(width: width, height: Self.height(shapes: shapes(subviews), width: width, offered: proposal.height ?? 100))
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
    @State private var image: CGImage?

    var body: some View {
        Color.ink
            .overlay { if let image { Image(decorative: image, scale: 1).resizable() } }
            .aspectRatio(image.map { CGFloat($0.width) / CGFloat($0.height) } ?? 4 / 3, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 6))
            .task(id: photo) { image = await model.after(photo, in: suggestion, side: 400) }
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
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
            .clipShape(.rect(cornerRadius: 6))
            .task(id: photo) { image = await model.after(photo, in: suggestion, side: 300) }
    }
}
