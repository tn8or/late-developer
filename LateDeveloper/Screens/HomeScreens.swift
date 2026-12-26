import Rules
import SwiftUI

struct WelcomeScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .hello, title: "Your photos, developed while you were busy.",
              line: "This is Dodge. He looks for photos you’d forgotten about and develops a copy.") {
            Dodge(mood: .idle).frame(maxHeight: 320)
        } actions: {
            Text("It all happens on this phone. Your originals stay as they are.").font(.small)
            Button("Let him look") { Task { await model.ask() } }.buttonStyle(BigButton())
        }
    }
}

struct RefusedScreen: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Stage(room: .hello, title: "He can’t see your photos.", line: "Let him in from Settings, under Photos.") {
            Dodge(mood: .shrug).frame(maxHeight: 320)
        } actions: {
            Button("Open Settings") {
                if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
            }
            .buttonStyle(BigButton())
        }
    }
}

struct WorkingScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .darkroom, title: "Don’t open the door.", line: line) {
            Tray()
        } actions: {
            if model.mayAskToNotify { TellMeButton(model: model) }
            Text("You can leave him to it. He carries on when the phone charges.")
                .font(.small)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }

    private var line: String {
        let progress = model.progress
        return progress.looked < progress.photos
            ? "He’s been through \(progress.looked.formatted()) of \(progress.photos.formatted()) photos."
            : "Ready when it’s ready."
    }
}

/// A photo that was shared to the app is on its way.
struct TakingScreen: View {
    var body: some View {
        Stage(room: .darkroom, title: "In the tray.", line: "Yours jumped the queue.") { Tray() } actions: {}
    }
}

struct UnreadableScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .hello, title: "He can’t make that out.", line: "It doesn’t open as a photo. Try another one.") {
            Dodge(mood: .shrug).frame(maxHeight: 320)
        } actions: {
            Button("Never mind") { model.dismissUnreadable() }.buttonStyle(BigButton())
        }
    }
}

struct NothingScreen: View {
    let model: DarkroomModel

    var body: some View {
        Stage(room: .quiet, title: "Nothing worth waking you for.", line: "He’ll have another go next time you charge.") {
            Dodge(mood: .asleep).frame(maxHeight: 360)
        } actions: {
            if model.mayAskToNotify { TellMeButton(model: model) }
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
    @State private var words: Found?

    private var photos: [String] { suggestion.photos.filter { $0.recipe != nil }.map(\.photo) }

    var body: some View {
        Stage(room: .found, title: words?.title ?? " ", line: words?.line ?? " ") {
            if photos.count == 1 { print } else { strips }
        } actions: {
            Button("Have a look") { Task { await model.open(suggestion) } }.buttonStyle(BigButton(text: .sunny))
        }
        .task { words = await model.found(suggestion) }
    }

    private var print: some View {
        VStack(spacing: -24) {
            PrintView(photo: photos[0], suggestion: suggestion, model: model)
                .frame(maxHeight: 300)
                .rotationEffect(.degrees(-3))
                .frame(maxWidth: .infinity, alignment: .leading)
            Dodge(mood: .ready).frame(maxHeight: 210).frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var strips: some View {
        let half = (photos.count + 1) / 2
        return VStack(spacing: -10) {
            FilmStrip(photos: Array(photos[..<half]), suggestion: suggestion, model: model).rotationEffect(.degrees(-3))
            FilmStrip(photos: Array(photos[half...]), suggestion: suggestion, model: model).rotationEffect(.degrees(2))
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

/// A length of film that runs off both sides of the screen.
struct FilmStrip: View {
    let photos: [String]
    let suggestion: Suggestion
    let model: DarkroomModel

    var body: some View {
        HStack(spacing: 8) {
            ForEach(photos, id: \.self) { FrameView(photo: $0, suggestion: suggestion, model: model) }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .padding(.vertical, 20)
        .background { FilmBase().padding(.horizontal, -60) }
        .accessibilityHidden(true)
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
