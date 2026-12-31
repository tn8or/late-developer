import Rules
import SwiftUI

/// One photo on the whole screen, to zoom in on. Before and after take each other's place.
struct CloseUp: View {
    struct Photo: Identifiable {
        var id: String
        var suggestion: Suggestion
        /// What is on screen already, until the sharper ones are ready.
        var before: CGImage?
        var after: CGImage
    }

    /// Fetches the sharper ones.
    struct Sharper {
        var after: () async -> CGImage?
        var before: () async -> CGImage?
    }

    let photo: Photo
    let sharper: Sharper
    let close: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showsBefore = false
    @State private var sharp = Sharp()

    /// Can be emptied, whoever still holds on to it after the photo is closed.
    @MainActor @Observable
    fileprivate final class Sharp {
        var before: CGImage?
        var after: CGImage?
    }

    var body: some View {
        ZStack {
            ZoomView(image: shown, shape: Double(photo.after.width) / Double(photo.after.height))
            .ignoresSafeArea()
            .accessibilityElement()
            .accessibilityLabel(showsBefore ? Text("Before") : Text("After"))
            .accessibilityAddTraits(.isImage)
            VStack {
                CornerButton(title: "Back", symbol: "chevron.left", action: close)
                    .keyboardShortcut(.cancelAction)
                    .foregroundStyle(.white)
                    .background(.black.opacity(0.5), in: .circle)
                    .padding(.leading, 8)
                    .besideWindowControls()
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer()
                if photo.before != nil {
                    HStack(spacing: 0) {
                        choice("Before", isChosen: showsBefore) { showsBefore = true }
                        choice("After", isChosen: !showsBefore) { showsBefore = false }
                    }
                    .padding(3)
                    .background(Color.ink, in: .capsule)
                    .overlay { Capsule().strokeBorder(.white, lineWidth: 3) }
                    .padding(.bottom, 16)
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        // One at a time, because each takes a lot of memory. After is seen first.
        .task {
            let after = await sharper.after()
            guard !Task.isCancelled else { return }
            sharp.after = after
            let before = await sharper.before()
            guard !Task.isCancelled else { return }
            sharp.before = before
        }
        .onDisappear {
            sharp.after = nil
            sharp.before = nil
        }
    }

    private var shown: CGImage {
        guard showsBefore, let before = sharp.before ?? photo.before else { return sharp.after ?? photo.after }
        return before
    }

    private func choice(_ name: LocalizedStringResource, isChosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            Text(name).font(.label).lineLimit(1).keepsWordsWhole().padding(.horizontal, textSize.isAccessibilitySize ? 14 : 24).frame(minHeight: 44)
                .background(isChosen ? Color.sunny : .clear, in: .capsule)
                .foregroundStyle(isChosen ? Color.ink : .white)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension View {
    /// Over the whole screen, or on a Mac the whole window.
    func closeUp(of photo: Binding<CloseUp.Photo?>, model: DarkroomModel) -> some View {
        closeUp(of: photo) { shown in
            CloseUp.Sharper {
                await model.closeUp(shown.id, in: shown.suggestion)
            } before: {
                await model.before(shown.id, side: Darkroom.closeUpSide)
            }
        }
    }

    func closeUp(of photo: Binding<CloseUp.Photo?>, sharper: @escaping (CloseUp.Photo) -> CloseUp.Sharper) -> some View {
        #if os(macOS)
        // Disabled, so the keys for keeping and binning don't reach the buttons below.
        disabled(photo.wrappedValue != nil)
            .accessibilityHidden(photo.wrappedValue != nil)
            .overlay {
                if let shown = photo.wrappedValue { CloseUp(photo: shown, sharper: sharper(shown)) { photo.wrappedValue = nil } }
            }
        #else
        fullScreenCover(item: photo) { shown in
            CloseUp(photo: shown, sharper: sharper(shown)) { photo.wrappedValue = nil }.statusBarHidden()
        }
        #endif
    }
}

/// How large a photo is before it is zoomed in on, and how close one can get.
enum Zoom {
    static let most: CGFloat = 6
    /// What a double tap gives.
    static let tapped: CGFloat = 3

    /// As large as fits in the space, with a shape that is width divided by height.
    static func fitted(_ shape: Double, in space: CGSize) -> CGSize {
        let width = min(space.width, space.height * shape)
        return CGSize(width: width, height: width / shape)
    }
}

#if os(macOS)
/// Pinch or double-click to zoom. Scroll or drag to move around.
private struct ZoomView: NSViewRepresentable {
    let image: CGImage
    let shape: Double

    func makeNSView(context: Context) -> ZoomScrollView { ZoomScrollView(shape: shape) }
    func updateNSView(_ view: ZoomScrollView, context: Context) { view.photo.image = image }
    static func dismantleNSView(_ view: ZoomScrollView, coordinator: ()) { view.photo.image = nil }
}

/// Without SwiftUI, which holds on to the views it draws inside a scroll view, and so to their pictures, after they are closed.
final class PhotoView: NSView {
    /// Set at once, because a view that has been closed is never asked to draw again.
    var image: CGImage? { didSet { if image !== oldValue { layer?.contents = image } } }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsPlacement = .scaleProportionallyToFill
        clipsToBounds = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.contents = image }
}

final class ZoomScrollView: NSScrollView {
    let photo = PhotoView()
    private let shape: Double
    private var space = CGSize.zero

    init(shape: Double) {
        self.shape = shape
        super.init(frame: .zero)
        contentView = CentredClipView()
        contentView.drawsBackground = false
        drawsBackground = false
        automaticallyAdjustsContentInsets = false
        allowsMagnification = true
        minMagnification = 1
        maxMagnification = Zoom.most
        documentView = photo
        let twice = NSClickGestureRecognizer(target: self, action: #selector(toggle))
        twice.numberOfClicksRequired = 2
        addGestureRecognizer(twice)
        addGestureRecognizer(NSPanGestureRecognizer(target: self, action: #selector(move)))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        guard bounds.size != space, bounds.width > 0, bounds.height > 0 else { return }
        space = bounds.size
        magnification = 1
        documentView?.setFrameSize(Zoom.fitted(shape, in: space))
        go(to: .zero)
    }

    @objc private func toggle(_ click: NSClickGestureRecognizer) {
        let view = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? self : animator()
        view.setMagnification(magnification > 1 ? 1 : Zoom.tapped, centeredAt: click.location(in: contentView))
    }

    @objc private func move(_ drag: NSPanGestureRecognizer) {
        let by = drag.translation(in: contentView), from = contentView.bounds.origin
        drag.setTranslation(.zero, in: contentView)
        go(to: CGPoint(x: from.x - by.x, y: from.y - by.y))
    }

    /// As near as the edges of the photo allow.
    private func go(to origin: CGPoint) {
        contentView.scroll(to: contentView.constrainBoundsRect(CGRect(origin: origin, size: contentView.bounds.size)).origin)
        reflectScrolledClipView(contentView)
    }
}

/// Keeps what is smaller than the window in the middle of it.
private final class CentredClipView: NSClipView {
    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard let size = documentView?.frame.size else { return rect }
        if size.width < rect.width { rect.origin.x = (size.width - rect.width) / 2 }
        if size.height < rect.height { rect.origin.y = (size.height - rect.height) / 2 }
        return rect
    }
}
#else
/// Pinch or double-tap to zoom. Drag to move around.
private struct ZoomView: UIViewRepresentable {
    let image: CGImage
    let shape: Double

    func makeUIView(context: Context) -> ZoomScrollView { ZoomScrollView(shape: shape) }
    func updateUIView(_ view: ZoomScrollView, context: Context) { view.photo.image = image }
    static func dismantleUIView(_ view: ZoomScrollView, coordinator: ()) { view.photo.image = nil }
}

/// Without SwiftUI, which on a Mac holds on to the views it draws inside a scroll view, and so to their pictures, after they are closed.
final class PhotoView: UIView {
    var image: CGImage? { didSet { if image !== oldValue { layer.contents = image } } }

    init() {
        super.init(frame: .zero)
        layer.contentsGravity = .resizeAspectFill
        clipsToBounds = true
        isUserInteractionEnabled = false
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
    let photo = PhotoView()
    private let shape: Double
    private var space = CGSize.zero

    init(shape: Double) {
        self.shape = shape
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = Zoom.most
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        addSubview(photo)
        let twice = UITapGestureRecognizer(target: self, action: #selector(toggle))
        twice.numberOfTapsRequired = 2
        addGestureRecognizer(twice)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != space {
            space = bounds.size
            zoomScale = 1
            photo.bounds.size = Zoom.fitted(shape, in: space)
            contentSize = photo.bounds.size
        }
        // In the middle of the screen where there is room to spare.
        photo.center = CGPoint(x: max(contentSize.width, space.width) / 2, y: max(contentSize.height, space.height) / 2)
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }

    @objc private func toggle(_ tap: UITapGestureRecognizer) {
        let isAnimated = !UIAccessibility.isReduceMotionEnabled
        if zoomScale > 1 { return setZoomScale(1, animated: isAnimated) }
        let at = tap.location(in: photo), size = CGSize(width: space.width / Zoom.tapped, height: space.height / Zoom.tapped)
        zoom(to: CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height), animated: isAnimated)
    }
}
#endif
