import SwiftUI

/// The film canister who does the work.
struct Dodge: View {
    enum Mood: String {
        case idle, working, ready, pleased, shrug, asleep
    }

    var mood: Mood
    /// Where he looks, from -1 (left) to 1 (right).
    var gaze: Double = 0
    /// The film is drawn out when it is shown elsewhere on the screen.
    var hasFilm = true

    var body: some View {
        ZStack {
            if hasFilm { Image(.Dodge.film).resizable() }
            Image(.Dodge.body).resizable()
            if mood == .asleep {
                Image(.Dodge.lidsClosed).resizable()
            } else {
                Pupils(gaze: gaze, down: mood == .working).fill(Color.ink)
                Image(.Dodge.lids).resizable()
            }
            arms.resizable()
        }
        .aspectRatio(260 / 300, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// With the mouth and the brow, which go with them.
    private var arms: Image {
        switch mood {
        case .idle, .asleep: Image(.Dodge.idle)
        case .working: Image(.Dodge.working)
        case .ready: Image(.Dodge.ready)
        case .pleased: Image(.Dodge.pleased)
        case .shrug: Image(.Dodge.shrug)
        }
    }
}

/// Drawn on the same 260 by 300 sheet as the pictures.
private struct Pupils: Shape {
    var gaze: Double
    var down: Bool

    var animatableData: Double {
        get { gaze }
        set { gaze = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let scale = rect.width / 260, radius = 7.5
        var path = Path()
        for x in [107.0, 153.0] {
            path.addEllipse(in: CGRect(
                x: (x + gaze * 7 - radius) * scale, y: ((down ? 108 : 103) - radius) * scale,
                width: radius * 2 * scale, height: radius * 2 * scale
            ))
        }
        return path
    }
}
