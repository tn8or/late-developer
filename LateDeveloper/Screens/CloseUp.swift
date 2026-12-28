import Rules
import SwiftUI

/// One photo on the whole screen, to zoom in on. Before and after take each other's place, so the same spot can be compared.
struct CloseUp: View {
    struct Photo: Identifiable {
        var id: String
        var suggestion: Suggestion
        /// What is on screen already, until the sharper ones are ready.
        var before: CGImage?
        var after: CGImage
        var crop: Crop
    }

    /// Fetches the sharper ones.
    struct Sharper {
        var after: () async -> CGImage?
        var before: () async -> CGImage?
    }

    let photo: Photo
    let sharper: Sharper
    let close: () -> Void
    @State private var showsBefore = false
    @State private var before: CGImage?
    @State private var after: CGImage?

    var body: some View {
        ZStack {
            ZoomView(shape: Double(photo.after.width) / Double(photo.after.height)) {
                BeforeAndAfter(before: before ?? photo.before, after: after ?? photo.after, crop: photo.crop, position: showsBefore ? 1 : 0)
            }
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
        // One at a time, because each takes a lot of memory. After is seen first.
        .task {
            after = await sharper.after()
            guard !Task.isCancelled else { return }
            before = await sharper.before()
        }
    }

    private func choice(_ name: LocalizedStringResource, isChosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            Text(name).font(.label).padding(.horizontal, 24).frame(minHeight: 44)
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
private struct ZoomView<Content: View>: NSViewRepresentable {
    let shape: Double
    @ViewBuilder let content: Content

    func makeNSView(context: Context) -> ZoomScrollView {
        let photo = NSHostingView(rootView: content)
        photo.sizingOptions = []
        photo.safeAreaRegions = []
        return ZoomScrollView(photo, shape: shape)
    }

    func updateNSView(_ view: ZoomScrollView, context: Context) {
        (view.documentView as? NSHostingView<Content>)?.rootView = content
    }
}

final class ZoomScrollView: NSScrollView {
    private let shape: Double
    private var space = CGSize.zero

    init(_ photo: NSView, shape: Double) {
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
        animator().setMagnification(magnification > 1 ? 1 : Zoom.tapped, centeredAt: click.location(in: contentView))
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
private struct ZoomView<Content: View>: UIViewRepresentable {
    let shape: Double
    @ViewBuilder let content: Content

    func makeCoordinator() -> UIHostingController<Content> {
        let host = UIHostingController(rootView: content)
        host.safeAreaRegions = []
        host.view.backgroundColor = .clear
        return host
    }

    func makeUIView(context: Context) -> ZoomScrollView { ZoomScrollView(context.coordinator.view, shape: shape) }
    func updateUIView(_ view: ZoomScrollView, context: Context) { context.coordinator.rootView = content }
}

final class ZoomScrollView: UIScrollView, UIScrollViewDelegate {
    private let photo: UIView
    private let shape: Double
    private var space = CGSize.zero

    init(_ photo: UIView, shape: Double) {
        self.photo = photo
        self.shape = shape
        super.init(frame: .zero)
        delegate = self
        maximumZoomScale = Zoom.most
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        photo.isUserInteractionEnabled = false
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
        if zoomScale > 1 { return setZoomScale(1, animated: true) }
        let at = tap.location(in: photo), size = CGSize(width: space.width / Zoom.tapped, height: space.height / Zoom.tapped)
        zoom(to: CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }
}
#endif
