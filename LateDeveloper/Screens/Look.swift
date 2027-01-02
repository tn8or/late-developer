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
    static let smallBold = custom("Figtree-Bold", size: 16, relativeTo: .callout)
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

extension Text {
    /// The font asks for far more air between its lines than a headline should have.
    func asHeadline() -> some View {
        font(.headline1).lineHeight(.multiple(factor: 1.05)).keepsWordsWhole().accessibilityAddTraits(.isHeader)
    }
}

extension View {
    /// Text that is large to begin with stops growing at more than twice the size, before a long word is wider than the phone.
    func keepsWordsWhole() -> some View { dynamicTypeSize(...DynamicTypeSize.accessibility3) }
}

extension EnvironmentValues {
    /// The space on this screen or in this window, and what is done with it.
    @Entry var stage = StagePlan(CGSize(width: 390, height: 760))
    /// Where the handle between before and after is when a photo opens: 0 shows all of the developed one.
    @Entry var lookStart = 0.0
}

/// How a screen uses its space. Only the space counts, so an iPad and a Mac window of the same size look the same.
struct StagePlan: Equatable {
    /// As wide as words and buttons get where there is room for more.
    static let column: CGFloat = 520
    static let margin: CGFloat = 24

    let size: CGSize
    /// In a wide, low space the words and buttons stand beside the art, and not above and below it.
    let isBeside: Bool
    /// How much larger the art may be than on a phone.
    let scale: CGFloat

    init(_ size: CGSize, mayStandBeside: Bool = true) {
        self.size = size
        isBeside = mayStandBeside && size.width >= 800 && size.width >= size.height * 1.2
        let words = Self.words(in: size.width)
        let room = isBeside
            ? min((size.width - words - 4 * Self.margin) / 472, size.height / 600)
            : min((size.width - 2 * Self.margin) / 472, size.height / 820)
        scale = min(max(room, 1), 2.4)
    }

    /// The column with the words when they stand beside the art.
    var words: CGFloat { Self.words(in: size.width) }
    /// The column when everything is above each other.
    var width: CGFloat { Self.column * scale }
    /// How far something in the middle has to go on to run off both sides.
    func overhang(past content: CGFloat) -> CGFloat { max((size.width - content) / 2, 0) + 36 }

    private static func words(in width: CGFloat) -> CGFloat { min(max(width * 0.3, 340), 420) }
}

/// A room with a headline at the top, something to look at in the middle and buttons at the bottom.
/// The middle gets smaller when there is little room, and it scrolls if large text needs the space.
struct Stage<Art: View, Actions: View>: View {
    var room: Room
    var title: Text
    var line: Text?
    /// Lets the middle use all of a wide window. The buttons stay as they are.
    var isWide = false
    /// False for what runs from side to side.
    var mayStandBeside = true
    @ViewBuilder var art: Art
    @ViewBuilder var actions: Actions

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GeometryReader { space in
            // Very large text needs the whole width.
            let plan = StagePlan(space.size, mayStandBeside: mayStandBeside && !textSize.isAccessibilitySize)
            let low = max(space.size.height, 560)
            // The same views in both, so nothing is fetched again when a window is resized.
            let layout = plan.isBeside
                ? AnyLayout(BesideLayout(words: plan.words, gap: 2 * StagePlan.margin, top: isWide ? 32 : 0))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            ScrollView {
                layout {
                    title.asHeadline().fixedSize(horizontal: false, vertical: true)
                    if let line { line.font(.reading).fixedSize(horizontal: false, vertical: true) }
                    art.frame(maxWidth: .infinity, minHeight: plan.isBeside ? nil : squeezes ? 150 : 220, maxHeight: .infinity)
                        .layoutValue(key: IsArt.self, value: true)
                    VStack(alignment: .leading, spacing: 12) { actions }
                        .frame(maxWidth: StagePlan.column, alignment: .leading)
                        .frame(maxWidth: .infinity)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, StagePlan.margin)
                .padding(.top, plan.isBeside && isWide ? 28 : 52)
                .padding(.bottom, plan.isBeside && isWide ? 28 : 12)
                #if os(macOS)
                // Windows come in all heights, so the middle gets what is left over. What needs more than that scrolls.
                .frame(height: squeezes ? nil : low)
                .frame(maxWidth: isWide || plan.isBeside ? .infinity : plan.width)
                .modifier(Squeeze(height: squeezes ? low : nil))
                #else
                .frame(height: plan.isBeside ? low : nil)
                .frame(maxWidth: isWide || plan.isBeside ? .infinity : plan.width, minHeight: squeezes || plan.isBeside ? nil : space.size.height)
                .modifier(Squeeze(height: !squeezes ? nil : plan.isBeside ? low : space.size.height))
                #endif
                .frame(maxWidth: .infinity)
                .background(alignment: .bottom) {
                    // High enough for Dodge's feet on the tallest phone. It goes on below the edge of the screen.
                    room.floor.frame(height: space.size.height * 0.3 + 200).padding(.bottom, -200)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollClipDisabled()
            .environment(\.stage, plan)
            .overlay(alignment: .top) {
                // What scrolls up goes behind this, and not in between the clock and the buttons in the corners.
                if !isWide { room.wall.frame(height: 48).ignoresSafeArea(edges: .top).accessibilityHidden(true) }
            }
        }
        .foregroundStyle(room.text)
        .background(room.wall.ignoresSafeArea())
        .preferredColorScheme(room.isDark ? .dark : .light)   // for the clock and the battery
        // VoiceOver would otherwise stay where a button of the last screen was.
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
    }

    /// A photo decides its own size, and very large text scrolls anyway.
    private var squeezes: Bool { !isWide && !textSize.isAccessibilitySize }
}

private struct IsArt: LayoutValueKey { static let defaultValue = false }

/// The words and buttons in a column on the leading side, and the art in all the rest.
struct BesideLayout: Layout {
    var words: CGFloat
    var gap: CGFloat
    /// Kept free above the words, for the button in the corner.
    var top: CGFloat
    private let spacing: CGFloat = 12
    /// Between the words and the buttons, which come last.
    private let beforeButtons: CGFloat = 28

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 1_000, height: 560))
        return CGSize(width: size.width, height: max(size.height, top + height(of: subviews.filter { !$0[IsArt.self] })))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = subviews.filter { !$0[IsArt.self] }
        var y = bounds.minY + max((bounds.height - height(of: column)) / 2, top)
        for (index, subview) in column.enumerated() {
            if index > 0 { y += index == column.count - 1 ? beforeButtons : spacing }
            let offer = ProposedViewSize(width: words, height: nil)
            subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: offer)
            y += subview.sizeThatFits(offer).height
        }
        let x = bounds.minX + words + gap
        for art in subviews where art[IsArt.self] {
            art.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: max(bounds.maxX - x, 0), height: bounds.height))
        }
    }

    private func height(of column: [LayoutSubview]) -> CGFloat {
        let heights = column.map { $0.sizeThatFits(ProposedViewSize(width: words, height: nil)).height }
        return heights.reduce(0, +) + spacing * CGFloat(max(column.count - 2, 0)) + (column.count > 1 ? beforeButtons : 0)
    }
}

extension View {
    /// Moves aside for the buttons that iPadOS puts in the corner of a window.
    func besideWindowControls() -> some View {
        #if os(iOS)
        containerCornerOffset(.leading)
        #else
        self
        #endif
    }
}

/// Offers the content `height`, although it is in something that scrolls. It only gets taller if it can't do with that.
private struct Squeeze: ViewModifier {
    let height: CGFloat?

    func body(content: Content) -> some View {
        if let height { SqueezeLayout(height: height) { content } } else { content }
    }
}

private struct SqueezeLayout: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: height)) ?? .zero
        return CGSize(width: size.width, height: max(size.height, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

struct BigButton: ButtonStyle {
    var fill = Color.ink
    var text = Color.white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.label)
            .keepsWordsWhole()
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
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
            .keepsWordsWhole()
            .underline()
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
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
