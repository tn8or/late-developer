import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    static let ink = Color(hex: 0x23121B)
    static let paper = Color(hex: 0xFFF6EA)
    static let film = Color(hex: 0x6B3147)
    static let sunny = Color(hex: 0xFFC629)
    static let blue = Color(hex: 0x2F5BEA)
}

extension Font {
    static let headline1 = custom("BagelFatOne-Regular", size: 40, relativeTo: .largeTitle)
    static let reading = custom("Figtree-Medium", size: 18, relativeTo: .body)
    static let small = custom("Figtree-Medium", size: 16, relativeTo: .callout)
    static let label = custom("Figtree-Bold", size: 18, relativeTo: .body)
    static let tag = custom("Figtree-Bold", size: 14, relativeTo: .footnote)
}

/// The rooms Dodge can be in. They look the same in light and dark mode, like printed colours.
struct Room {
    var wall: Color
    var floor: Color
    var text = Color.ink

    static let found = Room(wall: .sunny, floor: Color(hex: 0xF5A81C))
    static let kept = Room(wall: Color(hex: 0xFFB3CB), floor: Color(hex: 0xFF8FB2))
    static let binned = Room(wall: Color(hex: 0xFF8D78), floor: Color(hex: 0xFF6F58))
    static let quiet = Room(wall: Color(hex: 0x9ADBD3), floor: Color(hex: 0x6FC4BA))
    static let hello = Room(wall: Color(hex: 0xC9D6FF), floor: Color(hex: 0xA9BCFF))
    static let looking = Room(wall: .blue, floor: .blue, text: .white)
    /// Under the red lamp.
    static let darkroom = Room(wall: Color(hex: 0x821012), floor: Color(hex: 0x680C10), text: Color(hex: 0xFFC2B5))

    var isDark: Bool { text != .ink }
}

extension EnvironmentValues {
    /// How tall the room is on this phone, for what must fit in without scrolling.
    @Entry var stageHeight: Double = 760
}

/// A room with a headline at the top, something to look at in the middle and buttons at the bottom.
/// It scrolls if large text needs the space.
struct Stage<Art: View, Actions: View>: View {
    var room: Room
    var title: Text
    var line: Text?
    /// Lets the middle use a wide window. The buttons stay as they are.
    var isWide = false
    @ViewBuilder var art: Art
    @ViewBuilder var actions: Actions

    private static var column: CGFloat { 520 }

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    title.font(.headline1).lineSpacing(-4).accessibilityAddTraits(.isHeader)
                    if let line { line.font(.reading) }
                    art.frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
                    #if os(macOS)
                    VStack(spacing: 12) { actions }.frame(maxWidth: Self.column).frame(maxWidth: .infinity)
                    #else
                    actions
                    #endif
                }
                .padding(.horizontal, 24)
                .padding(.top, 52)
                .padding(.bottom, 12)
                #if os(macOS)
                // Windows come in all heights, so the middle gets what is left over.
                .frame(height: max(space.size.height, 560))
                .frame(maxWidth: isWide ? 1_100 : Self.column)
                #else
                .frame(maxWidth: Self.column, minHeight: space.size.height)
                #endif
                .frame(maxWidth: .infinity)
                .background(alignment: .bottom) {
                    room.floor.frame(height: space.size.height * 0.24).padding(.bottom, -200)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
            .environment(\.stageHeight, space.size.height)
        }
        .foregroundStyle(room.text)
        .background(room.wall.ignoresSafeArea())
        .preferredColorScheme(room.isDark ? .dark : .light)   // for the clock and the battery
    }
}

struct BigButton: ButtonStyle {
    var fill = Color.ink
    var text = Color.white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.label)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(fill, in: .rect(cornerRadius: 29))
            .overlay { RoundedRectangle(cornerRadius: 29).strokeBorder(Color.ink, lineWidth: 3) }
            .foregroundStyle(text)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct TextButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.label)
            .underline()
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// A small label on a photo that can be tapped.
struct TagButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.tag)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(.white, in: .capsule)
            .overlay { Capsule().strokeBorder(Color.ink, lineWidth: 3) }
            .foregroundStyle(Color.ink)
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// A round button in a top corner, on every kind of room.
struct CornerButton: View {
    var title: LocalizedStringResource
    var symbol: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title2.weight(.semibold)).frame(width: 48, height: 48).contentShape(.rect)
        }
        .accessibilityLabel(title)
        .buttonStyle(.plain)
    }
}
