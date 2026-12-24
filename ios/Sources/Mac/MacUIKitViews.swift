// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// Workspace's files are shared with the iOS app and say UIView, UIButton and so on. These are
// the parts of UIKit they use, made of AppKit, so that there's one Workspace to keep and not
// two. It isn't a copy of UIKit: what Workspace doesn't use isn't here.
//
// This file has the views. MacUIKitControls has the controls, MacUIKitTables the tables,
// MacUIKitControllers the view controllers and what they present, and MacUIKitEvents the
// gestures and keys.

import AppKit

typealias UIEdgeInsets = NSEdgeInsets
typealias UILayoutGuide = NSLayoutGuide
typealias UILayoutPriority = NSLayoutConstraint.Priority
typealias UIImage = NSImage

extension NSEdgeInsets {
    static let zero = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
}

extension CGRect {
    func inset(by insets: NSEdgeInsets) -> CGRect {
        CGRect(x: minX + insets.left, y: minY + insets.top,
               width: width - insets.left - insets.right, height: height - insets.top - insets.bottom)
    }
}

// MARK: - Colours, fonts, pictures and paths

extension NSColor {
    static var secondaryLabel: NSColor { .secondaryLabelColor }
    static var separator: NSColor { .separatorColor }

    /// AppKit's own raises for a colour that has no such form, and says nothing.
    func getRed(_ red: inout CGFloat, green: inout CGFloat, blue: inout CGFloat, alpha: inout CGFloat) -> Bool {
        guard let rgb = usingColorSpace(.sRGB) else { return false }
        (red, green, blue, alpha) = (rgb.redComponent, rgb.greenComponent, rgb.blueComponent, rgb.alphaComponent)
        return true
    }

    func getWhite(_ white: inout CGFloat, alpha: inout CGFloat) -> Bool {
        guard let grey = usingColorSpace(.genericGamma22Gray) else { return false }
        (white, alpha) = (grey.whiteComponent, grey.alphaComponent)
        return true
    }
}

extension NSFont {
    static func preferredFont(forTextStyle style: NSFont.TextStyle) -> NSFont {
        preferredFont(forTextStyle: style, options: [:])
    }
}

extension NSImage {
    enum RenderingMode { case automatic, alwaysTemplate, alwaysOriginal }

    convenience init?(systemName: String) {
        self.init(systemSymbolName: systemName, accessibilityDescription: nil)
    }

    convenience init?(systemName: String, withConfiguration configuration: NSImage.SymbolConfiguration) {
        guard let symbol = NSImage(systemSymbolName: systemName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return nil }
        self.init(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            return true
        }
        isTemplate = true
    }

    convenience init(cgImage: CGImage) {
        self.init(cgImage: cgImage, size: CGSize(width: cgImage.width, height: cgImage.height))
    }

    func withRenderingMode(_ mode: RenderingMode) -> NSImage {
        guard let copy = copy() as? NSImage else { return self }
        copy.isTemplate = mode == .alwaysTemplate
        return copy
    }

    /// Draws a template in `tint`, and anything else as it is. `rect` is in a flipped view.
    func draw(in rect: CGRect, tint: NSColor) {
        guard isTemplate, let context = NSGraphicsContext.current?.cgContext else {
            draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return
        }
        context.beginTransparencyLayer(in: rect, auxiliaryInfo: nil)
        draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        tint.setFill()
        rect.fill(using: .sourceIn)
        context.endTransparencyLayer()
    }
}

final class UIGraphicsImageRendererFormat {
    var opaque = false
    var scale: CGFloat = PlatformApp.screenScale
    static func `default`() -> UIGraphicsImageRendererFormat { UIGraphicsImageRendererFormat() }
}

struct UIGraphicsImageRendererContext {
    let cgContext: CGContext
}

/// Pictures with the origin at the top left, as on iOS.
struct UIGraphicsImageRenderer {
    let size: CGSize
    var format = UIGraphicsImageRendererFormat()

    func image(actions: (UIGraphicsImageRendererContext) -> Void) -> NSImage {
        let width = max(1, Int((size.width * format.scale).rounded(.up)))
        let height = max(1, Int((size.height * format.scale).rounded(.up)))
        let alpha: CGImageAlphaInfo = format.opaque ? .noneSkipLast : .premultipliedLast
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: alpha.rawValue) else { return NSImage(size: size) }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: format.scale, y: -format.scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        actions(UIGraphicsImageRendererContext(cgContext: context))
        NSGraphicsContext.restoreGraphicsState()
        guard let picture = context.makeImage() else { return NSImage(size: size) }
        return NSImage(cgImage: picture, size: size)
    }
}

func UIRectFill(_ rect: CGRect) {
    rect.fill()
}

/// NSBezierPath has other names for the same things, and no `cgPath` before macOS 14.
final class UIBezierPath {
    private let path = CGMutablePath()
    var lineWidth: CGFloat = 1
    var lineCapStyle: CGLineCap = .butt
    var cgPath: CGPath { path }

    init() {}

    init(ovalIn rect: CGRect) {
        path.addEllipse(in: rect)
    }

    init(roundedRect rect: CGRect, cornerRadius: CGFloat) {
        let radius = max(0, min(cornerRadius, min(rect.width, rect.height) / 2))
        path.addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
    }

    /// Clockwise as it looks with the origin at the top left, where y grows downwards.
    init(arcCenter: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool) {
        path.addArc(center: arcCenter, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: !clockwise)
    }

    func move(to point: CGPoint) { path.move(to: point) }
    func addLine(to point: CGPoint) { path.addLine(to: point) }
    func addCurve(to point: CGPoint, controlPoint1: CGPoint, controlPoint2: CGPoint) {
        path.addCurve(to: point, control1: controlPoint1, control2: controlPoint2)
    }
    func close() { path.closeSubpath() }

    func fill() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.addPath(path)
        context.fillPath()
    }

    func stroke() {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setLineWidth(lineWidth)
        context.setLineCap(lineCapStyle)
        context.addPath(path)
        context.strokePath()
        context.restoreGState()
    }
}

// MARK: - The view

enum UIUserInterfaceStyle { case unspecified, light, dark }

struct UITraitCollection {
    let userInterfaceStyle: UIUserInterfaceStyle
    let displayScale: CGFloat
}

struct UIAccessibilityTraits: OptionSet {
    let rawValue: Int
    static let none: UIAccessibilityTraits = []
    static let button = UIAccessibilityTraits(rawValue: 1)
    static let selected = UIAccessibilityTraits(rawValue: 2)
    static let header = UIAccessibilityTraits(rawValue: 4)
    static let staticText = UIAccessibilityTraits(rawValue: 8)
    static let updatesFrequently = UIAccessibilityTraits(rawValue: 16)
    static let link = UIAccessibilityTraits(rawValue: 32)
}

extension NSView.AutoresizingMask {
    static let flexibleWidth: NSView.AutoresizingMask = .width
    static let flexibleHeight: NSView.AutoresizingMask = .height
}

/// What Workspace asks of any view, its superview or a web view included.
extension NSView {
    static let layoutFittingCompressedSize = CGSize.zero

    /// Without taking the view out and putting it back, which would end a terminal's hold on its
    /// session and drop the keyboard.
    func bringSubviewToFront(_ view: NSView) {
        guard view.superview === self, subviews.last !== view else { return }
        let front = Unmanaged.passUnretained(view).toOpaque()
        sortSubviews({ first, second, context in
            guard let context else { return .orderedSame }
            if Unmanaged.passUnretained(first).toOpaque() == UnsafeMutableRawPointer(context) { return .orderedDescending }
            if Unmanaged.passUnretained(second).toOpaque() == UnsafeMutableRawPointer(context) { return .orderedAscending }
            return .orderedSame
        }, context: front)
    }

    func insertSubview(_ view: NSView, belowSubview sibling: NSView) {
        addSubview(view, positioned: .below, relativeTo: sibling)
    }

    func insertSubview(_ view: NSView, at index: Int) {
        guard index < subviews.count else { return addSubview(view) }
        addSubview(view, positioned: .below, relativeTo: subviews[index])
    }

    func setNeedsLayout() { needsLayout = true }
    func setNeedsDisplay() { needsDisplay = true }

    /// Twice, since a label that wraps only knows its height once it has its width.
    func layoutIfNeeded() {
        layoutSubtreeIfNeeded()
        layoutSubtreeIfNeeded()
    }

    func systemLayoutSizeFitting(_ target: CGSize) -> CGSize {
        layoutIfNeeded()
        return fittingSize
    }

    /// The view controller whose view this is in.
    var owningController: UIViewController? {
        var view: NSView? = self
        while let current = view {
            if let controller = (current as? UIView)?.viewController { return controller }
            view = current.superview
        }
        return nil
    }
}

/// On iOS a window is a view too, and a rectangle from no window at all is on the screen.
extension NSWindow {
    func convert(_ rect: CGRect, from window: NSWindow?) -> CGRect { convertFromScreen(rect) }
}

extension NSView {
    func convert(_ rect: CGRect, from window: NSWindow) -> CGRect { convert(rect, from: nil as NSView?) }
}

/// AppKit sets a view's layer up its own way as the view changes. These are Workspace's to say.
private final class MacUIKitLayer: CALayer {
    var holdsShadow = false
    override var shadowOpacity: Float {
        get { super.shadowOpacity }
        set { if newValue > 0 || !holdsShadow { super.shadowOpacity = newValue } }
    }
}

class UIView: NSView {
    enum ContentMode { case scaleToFill, scaleAspectFit, scaleAspectFill, redraw, center }

    struct AnimationOptions: OptionSet {
        let rawValue: Int
        static let beginFromCurrentState = AnimationOptions(rawValue: 1)
        static let curveEaseOut = AnimationOptions(rawValue: 2)
        static let allowUserInteraction = AnimationOptions(rawValue: 4)
    }

    weak var viewController: UIViewController?

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        // Never, for a view that makes its own layer.
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func makeBackingLayer() -> CALayer { MacUIKitLayer() }

    private func applyScale() {
        guard let layer, let scale = window?.backingScaleFactor, layer.contentsScale != scale else { return }
        layer.contentsScale = scale
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        applyScale()
    }

    override var layer: CALayer! {
        get { super.layer }
        set { super.layer = newValue }
    }

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Looks

    var backgroundColor: UIColor? { didSet { applyBackground() } }
    var contentMode: ContentMode = .scaleToFill
    var transform = CGAffineTransform.identity
    var alpha: CGFloat {
        get { alphaValue }
        set { alphaValue = newValue }
    }

    private var ownTint: UIColor?
    /// Its own, or the nearest one above it.
    var tintColor: UIColor! {
        get {
            var view: NSView? = self
            while let current = view {
                if let tint = (current as? UIView)?.ownTint { return tint }
                view = current.superview
            }
            return .controlAccentColor
        }
        set {
            ownTint = newValue
            tintColorDidChange()
        }
    }

    func tintColorDidChange() {
        needsDisplay = true
        for case let view as UIView in subviews where view.ownTint == nil {
            view.tintColorDidChange()
        }
    }

    private func applyBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = backgroundColor?.cgColor
        }
    }

    override var clipsToBounds: Bool {
        didSet { layer?.masksToBounds = clipsToBounds }
    }

    /// AppKit puts its own shadow, none, on a layer that has one unless the view says it has one.
    override func viewWillDraw() {
        super.viewWillDraw()
        (layer as? MacUIKitLayer)?.holdsShadow = true
    }

    private var lastStyle = UIUserInterfaceStyle.unspecified
    var traitCollection: UITraitCollection {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return UITraitCollection(userInterfaceStyle: dark ? .dark : .light,
                                 displayScale: window?.backingScaleFactor ?? PlatformApp.screenScale)
    }

    func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {}

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyBackground()
        let previous = UITraitCollection(userInterfaceStyle: lastStyle, displayScale: traitCollection.displayScale)
        lastStyle = traitCollection.userInterfaceStyle
        traitCollectionDidChange(previous)
    }

    // MARK: Layout

    var layoutMargins = UIEdgeInsets.zero
    var directionalLayoutMargins: NSDirectionalEdgeInsets {
        get { NSDirectionalEdgeInsets(top: layoutMargins.top, leading: layoutMargins.left, bottom: layoutMargins.bottom, trailing: layoutMargins.right) }
        set { layoutMargins = UIEdgeInsets(top: newValue.top, left: newValue.leading, bottom: newValue.bottom, right: newValue.trailing) }
    }

    /// A Mac has no keyboard on the screen, so this is the view's bottom edge.
    private(set) lazy var keyboardLayoutGuide: UILayoutGuide = {
        let guide = UILayoutGuide()
        addLayoutGuide(guide)
        NSLayoutConstraint.activate([
            guide.leadingAnchor.constraint(equalTo: leadingAnchor),
            guide.trailingAnchor.constraint(equalTo: trailingAnchor),
            guide.topAnchor.constraint(equalTo: bottomAnchor),
            guide.heightAnchor.constraint(equalToConstant: 0),
        ])
        return guide
    }()

    func layoutSubviews() {}

    override func layout() {
        super.layout()
        layoutSubviews()
        viewController?.viewDidLayoutSubviews()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed {
            needsLayout = true
            if contentMode == .redraw { needsDisplay = true }
        }
    }

    func sizeToFit() {
        let size = intrinsicContentSize
        setFrameSize(size.width == UIView.noIntrinsicMetric ? fittingSize : size)
    }

    override var isHidden: Bool {
        didSet {
            if oldValue != isHidden { (superview as? UIStackView)?.arrangementChanged() }
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        viewController?.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyBackground()
        applyScale()
        viewController?.viewDidMoveToWindow()
    }

    // MARK: Animation

    static func animate(withDuration duration: TimeInterval, delay: TimeInterval = 0, options: AnimationOptions = [],
                        animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.allowsImplicitAnimation = true
            animations()
        }, completionHandler: {
            completion?(true)
        })
    }

    // MARK: Events

    var isUserInteractionEnabled = true

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isUserInteractionEnabled, alphaValue > 0.01 else { return nil }
        return super.hitTest(point)
    }

    /// The mouse goes to gestures and controls, as touches do. What neither took ends here: AppKit
    /// would hand it on, and a press on a window's title bar began a selection in the terminal
    /// behind that window.
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {
        for view in sequence(first: self as NSView, next: \.superview) {
            guard let menu = view.menu(for: event) else { continue }
            return NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
    }
    override func rightMouseUp(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) { superview?.scrollWheel(with: event) }

    var keyCommands: [UIKeyCommand]? { nil }
    var canBecomeFirstResponder: Bool { false }
    override var acceptsFirstResponder: Bool { canBecomeFirstResponder }
    var isFirstResponder: Bool { window?.firstResponder === self }

    private var isChangingResponder = false

    /// UIKit's is a request, and AppKit's the answer to one.
    @discardableResult
    override func becomeFirstResponder() -> Bool {
        guard canBecomeFirstResponder, let window else { return false }
        guard !isChangingResponder, window.firstResponder !== self else { return true }
        isChangingResponder = true
        defer { isChangingResponder = false }
        return window.makeFirstResponder(self)
    }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        guard !isChangingResponder, let window, window.firstResponder === self else { return true }
        isChangingResponder = true
        defer { isChangingResponder = false }
        return window.makeFirstResponder(nil)
    }

    func reloadInputViews() {}

    /// The controller comes between its view and the view above, as in UIKit.
    override var nextResponder: NSResponder? {
        get { viewController ?? super.nextResponder }
        set { super.nextResponder = newValue }
    }

    func addInteraction(_ interaction: UIDropInteraction) {
        interaction.view = self
        dropInteractions.append(interaction)
    }
    private(set) var dropInteractions: [UIDropInteraction] = []

    private var ownTag = 0
    override var tag: Int {
        get { ownTag }
        set { ownTag = newValue }
    }

    // MARK: Accessibility

    var accessibilityLabel: String? {
        get { accessibilityLabel() }
        set { setAccessibilityLabel(newValue) }
    }
    var accessibilityHint: String? {
        get { accessibilityHelp() }
        set { setAccessibilityHelp(newValue) }
    }
    var accessibilityValue: String? {
        get { accessibilityValue() as? String }
        set { setAccessibilityValue(newValue) }
    }
    var accessibilityIdentifier: String? {
        get { accessibilityIdentifier() }
        set { setAccessibilityIdentifier(newValue ?? "") }
    }
    var isAccessibilityElement: Bool {
        get { isAccessibilityElement() }
        set { setAccessibilityElement(newValue) }
    }
    var accessibilityTraits: UIAccessibilityTraits = [] {
        didSet {
            if accessibilityTraits.contains(.button) { setAccessibilityRole(.button) }
            if accessibilityTraits.contains(.staticText) { setAccessibilityRole(.staticText) }
            setAccessibilitySelected(accessibilityTraits.contains(.selected))
        }
    }
}

// MARK: - Labels

final class UILabel: UIView {
    var text: String? {
        get { content?.string }
        set { content = newValue.map { NSAttributedString(string: $0) }; isPlain = true; changed() }
    }
    var attributedText: NSAttributedString? {
        get { content }
        set { content = newValue; isPlain = false; changed() }
    }
    var font: UIFont! = .systemFont(ofSize: 17) { didSet { changed() } }
    var textColor: UIColor! = .labelColor { didSet { needsDisplay = true } }
    var textAlignment: NSTextAlignment = .natural { didSet { needsDisplay = true } }
    var lineBreakMode: NSLineBreakMode = .byTruncatingTail { didSet { needsDisplay = true } }
    var numberOfLines = 1 { didSet { changed() } }
    var adjustsFontSizeToFitWidth = false { didSet { needsDisplay = true } }
    var minimumScaleFactor: CGFloat = 0

    private var content: NSAttributedString?
    private var isPlain = true
    private var wrapWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func accessibilityValue() -> Any? { super.accessibilityValue() ?? content?.string }

    private func changed() {
        invalidateIntrinsicContentSize()
        needsDisplay = true
        superview?.needsLayout = superview is UIButton || superview is UITableViewCell || superview?.needsLayout == true
    }

    private func drawn(scale: CGFloat = 1) -> NSAttributedString {
        guard let content, content.length > 0 else { return NSAttributedString() }
        let result = NSMutableAttributedString(attributedString: content)
        let whole = NSRange(location: 0, length: result.length)
        if isPlain {
            result.addAttributes([.font: scale == 1 ? font! : font.withSize(font.pointSize * scale),
                                  .foregroundColor: textColor!], range: whole)
        }
        result.enumerateAttribute(.paragraphStyle, in: whole) { value, range, _ in
            let style = ((value as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
            if value == nil { style.alignment = textAlignment }
            style.lineBreakMode = numberOfLines == 1 ? lineBreakMode : .byWordWrapping
            result.addAttribute(.paragraphStyle, value: style, range: range)
        }
        return result
    }

    /// The size the text takes in `width`, as many lines as it may have.
    func textSize(width: CGFloat) -> CGSize {
        let text = drawn()
        guard text.length > 0 else { return CGSize(width: 0, height: 0) }
        let limit = width > 0 ? width : .greatestFiniteMagnitude
        var size = text.boundingRect(with: CGSize(width: limit, height: .greatestFiniteMagnitude),
                                     options: [.usesLineFragmentOrigin, .usesFontLeading]).size
        if numberOfLines > 0, isPlain {
            size.height = min(size.height, ceil(font.lineHeight) * CGFloat(numberOfLines) + 2)
        }
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    override var intrinsicContentSize: CGSize { textSize(width: numberOfLines == 1 ? 0 : wrapWidth) }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if numberOfLines != 1, abs(newSize.width - wrapWidth) > 0.5 {
            wrapWidth = newSize.width
            invalidateIntrinsicContentSize()
        }
    }

    override func draw(_ rect: CGRect) {
        var text = drawn()
        guard text.length > 0 else { return }
        var size = textSize(width: numberOfLines == 1 ? 0 : bounds.width)
        if adjustsFontSizeToFitWidth, isPlain, numberOfLines == 1, size.width > bounds.width, size.width > 0 {
            text = drawn(scale: max(minimumScaleFactor, bounds.width / size.width * 0.99))
            size.height = ceil(text.size().height)
        }
        let height = min(size.height, bounds.height)
        let area = CGRect(x: 0, y: ((bounds.height - height) / 2).rounded(), width: bounds.width, height: height + 1)
        text.draw(with: area, options: [.usesLineFragmentOrigin, .usesFontLeading, .truncatesLastVisibleLine])
    }
}

// MARK: - Pictures

final class UIImageView: UIView {
    var image: UIImage? {
        didSet {
            if oldValue?.size != image?.size { invalidateIntrinsicContentSize() }
            needsDisplay = true
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        layerContentsRedrawPolicy = .duringViewResize
    }

    convenience init(image: UIImage?) {
        self.init(frame: CGRect(origin: .zero, size: image?.size ?? .zero))
        self.image = image
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: CGSize {
        image?.size ?? CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    }

    override func draw(_ rect: CGRect) {
        guard let image, image.size.width > 0, image.size.height > 0 else { return }
        var size = bounds.size
        switch contentMode {
        case .scaleAspectFit, .scaleAspectFill:
            let across = bounds.width / image.size.width, down = bounds.height / image.size.height
            let scale = contentMode == .scaleAspectFit ? min(across, down) : max(across, down)
            size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        case .center:
            size = image.size
        case .scaleToFill, .redraw:
            break
        }
        let area = CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        image.draw(in: area, tint: tintColor)
    }
}

// MARK: - Stacks

/// UIStackView's rules, which NSStackView's differ from where a view is hidden or should fill.
final class UIStackView: UIView {
    enum Alignment { case fill, leading, center, trailing, top, bottom }
    enum Distribution { case fill, fillEqually }

    private(set) var arrangedSubviews: [NSView] = []
    var axis: NSUserInterfaceLayoutOrientation = .horizontal { didSet { arrangementChanged() } }
    var alignment = Alignment.fill { didSet { arrangementChanged() } }
    var distribution = Distribution.fill { didSet { if distribution != oldValue { arrangementChanged() } } }
    var spacing: CGFloat = 0 { didSet { if spacing != oldValue { arrangementChanged() } } }
    var isLayoutMarginsRelativeArrangement = false { didSet { arrangementChanged() } }
    override var layoutMargins: UIEdgeInsets { didSet { arrangementChanged() } }

    private var customSpacing: [ObjectIdentifier: CGFloat] = [:]
    private var arrangement: [NSLayoutConstraint] = []

    deinit {
        // AppKit takes the subviews out next, and a view on its way out must not ask for layout.
        arrangedSubviews = []
    }

    convenience init(arrangedSubviews: [NSView]) {
        self.init(frame: .zero)
        arrangedSubviews.forEach(addArrangedSubview)
    }

    func addArrangedSubview(_ view: NSView) {
        insertArrangedSubview(view, at: arrangedSubviews.count)
    }

    func insertArrangedSubview(_ view: NSView, at index: Int) {
        arrangedSubviews.removeAll { $0 === view }
        view.translatesAutoresizingMaskIntoConstraints = false
        if view.superview !== self { addSubview(view) }
        arrangedSubviews.insert(view, at: min(index, arrangedSubviews.count))
        arrangementChanged()
    }

    func removeArrangedSubview(_ view: NSView) {
        arrangedSubviews.removeAll { $0 === view }
        arrangementChanged()
    }

    override func willRemoveSubview(_ subview: NSView) {
        super.willRemoveSubview(subview)
        if arrangedSubviews.contains(where: { $0 === subview }) {
            removeArrangedSubview(subview)
        }
    }

    func setCustomSpacing(_ spacing: CGFloat, after view: NSView) {
        customSpacing[ObjectIdentifier(view)] = spacing
        arrangementChanged()
    }

    func arrangementChanged() {
        NSLayoutConstraint.deactivate(arrangement)
        arrangement = constraintsForArrangement()
        NSLayoutConstraint.activate(arrangement)
        needsLayout = true
    }

    private func constraintsForArrangement() -> [NSLayoutConstraint] {
        let margins = isLayoutMarginsRelativeArrangement ? layoutMargins : .zero
        let across = axis == .horizontal
        let shown = arrangedSubviews.filter { !$0.isHidden }
        guard let first = shown.first, let last = shown.last else {
            let none = across ? widthAnchor.constraint(equalToConstant: margins.left + margins.right)
                              : heightAnchor.constraint(equalToConstant: margins.top + margins.bottom)
            none.priority = .defaultLow
            return [none]
        }
        var made: [NSLayoutConstraint] = []
        func soft(_ constraint: NSLayoutConstraint, _ priority: Float) -> NSLayoutConstraint {
            constraint.priority = UILayoutPriority(priority)
            return constraint
        }
        if across {
            made.append(first.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margins.left))
            made.append(trailingAnchor.constraint(equalTo: last.trailingAnchor, constant: margins.right))
        } else {
            made.append(first.topAnchor.constraint(equalTo: topAnchor, constant: margins.top))
            made.append(bottomAnchor.constraint(equalTo: last.bottomAnchor, constant: margins.bottom))
        }
        for (previous, view) in zip(shown, shown.dropFirst()) {
            let gap = customSpacing[ObjectIdentifier(previous)] ?? spacing
            made.append(across ? view.leadingAnchor.constraint(equalTo: previous.trailingAnchor, constant: gap)
                               : view.topAnchor.constraint(equalTo: previous.bottomAnchor, constant: gap))
            if distribution == .fillEqually {
                made.append(across ? view.widthAnchor.constraint(equalTo: first.widthAnchor)
                                   : view.heightAnchor.constraint(equalTo: first.heightAnchor))
            }
        }
        for view in shown {
            if across {
                let top = view.topAnchor.constraint(equalTo: topAnchor, constant: margins.top)
                let bottom = bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: margins.bottom)
                switch alignment {
                case .fill, .leading, .trailing:
                    made += [top, bottom]
                case .top:
                    made += [top, bottomAnchor.constraint(greaterThanOrEqualTo: view.bottomAnchor, constant: margins.bottom)]
                case .bottom:
                    made += [bottom, view.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: margins.top)]
                case .center:
                    made += [view.centerYAnchor.constraint(equalTo: centerYAnchor, constant: (margins.top - margins.bottom) / 2),
                             soft(view.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: margins.top), 999)]
                }
            } else {
                let leading = view.leadingAnchor.constraint(equalTo: leadingAnchor, constant: margins.left)
                let trailing = trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: margins.right)
                switch alignment {
                case .fill, .top, .bottom:
                    made += [leading, trailing]
                case .leading:
                    made += [leading, trailingAnchor.constraint(greaterThanOrEqualTo: view.trailingAnchor, constant: margins.right)]
                case .trailing:
                    made += [trailing, view.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: margins.left)]
                case .center:
                    made += [view.centerXAnchor.constraint(equalTo: centerXAnchor, constant: (margins.left - margins.right) / 2),
                             soft(view.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: margins.left), 999)]
                }
            }
        }
        // No bigger across than its contents need, unless something else asks for it.
        if alignment != .fill {
            made.append(soft(across ? heightAnchor.constraint(equalToConstant: 0) : widthAnchor.constraint(equalToConstant: 0), 20))
        }
        return made
    }
}

// MARK: - Scrolling

@MainActor
@objc protocol UIScrollViewDelegate: AnyObject {
    @objc optional func scrollViewDidScroll(_ scrollView: UIScrollView)
    @objc optional func scrollViewDidZoom(_ scrollView: UIScrollView)
    @objc optional func viewForZooming(in scrollView: UIScrollView) -> UIView?
}

/// Scrolls what it holds, or lets the scroll view around it do so.
final class MacUIKitScrollView: NSScrollView {
    var isScrollEnabled = true

    override func scrollWheel(with event: NSEvent) {
        let document = documentView?.frame.size ?? .zero
        let room = contentView.bounds.size
        let fits = document.height <= room.height + 0.5 && document.width <= room.width + 0.5
        guard isScrollEnabled, !fits || magnification > 1 else {
            // Past the view this is in, or it would come straight back.
            superview?.superview?.scrollWheel(with: event)
            return
        }
        super.scrollWheel(with: event)
    }
}

private final class MacUIKitClipView: NSClipView {
    /// A picture smaller than the window stays in its middle.
    var centers = false
    override var isFlipped: Bool { true }

    override func constrainBoundsRect(_ proposed: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposed)
        guard centers, let document = documentView?.frame else { return rect }
        if rect.width > document.width { rect.origin.x = (document.width - rect.width) / 2 }
        if rect.height > document.height { rect.origin.y = (document.height - rect.height) / 2 }
        return rect
    }
}

class UIScrollView: UIView {
    let scroller = MacUIKitScrollView()
    private let clip = MacUIKitClipView()
    /// Holds the subviews, and is as big as they say.
    private let document = UIView()
    private(set) var contentLayoutGuide = UILayoutGuide()
    private(set) var frameLayoutGuide = UILayoutGuide()
    weak var delegate: UIScrollViewDelegate?

    /// A text view brings a document of its own.
    var ownDocument: NSView? { nil }
    var documentContent: UIView { document }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clip.drawsBackground = false
        scroller.contentView = clip
        scroller.drawsBackground = false
        scroller.borderType = .noBorder
        scroller.scrollerStyle = .overlay
        scroller.hasVerticalScroller = true
        scroller.hasHorizontalScroller = true
        scroller.autohidesScrollers = true
        scroller.verticalScrollElasticity = .automatic
        scroller.horizontalScrollElasticity = .automatic
        scroller.frame = bounds
        scroller.autoresizingMask = [.width, .height]
        super.addSubview(scroller)
        addLayoutGuide(frameLayoutGuide)
        NSLayoutConstraint.activate([
            frameLayoutGuide.topAnchor.constraint(equalTo: topAnchor),
            frameLayoutGuide.bottomAnchor.constraint(equalTo: bottomAnchor),
            frameLayoutGuide.leadingAnchor.constraint(equalTo: leadingAnchor),
            frameLayoutGuide.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        if let ownDocument {
            scroller.documentView = ownDocument
        } else {
            installDocument()
        }
        clip.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(boundsMoved), name: NSView.boundsDidChangeNotification, object: clip)
        NotificationCenter.default.addObserver(self, selector: #selector(magnified), name: NSScrollView.didEndLiveMagnifyNotification, object: scroller)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private func installDocument() {
        document.translatesAutoresizingMaskIntoConstraints = false
        scroller.documentView = document
        document.addLayoutGuide(contentLayoutGuide)
        let width = document.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor)
        let height = document.heightAnchor.constraint(equalToConstant: 0)
        width.priority = UILayoutPriority(40)
        height.priority = UILayoutPriority(40)
        NSLayoutConstraint.activate([
            document.topAnchor.constraint(equalTo: clip.topAnchor),
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            width, height,
            contentLayoutGuide.topAnchor.constraint(equalTo: document.topAnchor),
            contentLayoutGuide.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            contentLayoutGuide.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            contentLayoutGuide.trailingAnchor.constraint(equalTo: document.trailingAnchor),
        ])
    }

    override func addSubview(_ view: NSView) {
        document.addSubview(view)
    }

    @objc private func boundsMoved() {
        didScroll()
        delegate?.scrollViewDidScroll?(self)
    }

    func didScroll() {}

    @objc private func magnified() {
        delegate?.scrollViewDidZoom?(self)
    }

    // MARK: Position

    var contentSize: CGSize { scroller.documentView?.frame.size ?? .zero }

    var contentOffset: CGPoint {
        get { clip.bounds.origin }
        set { setContentOffset(newValue, animated: false) }
    }

    func setContentOffset(_ offset: CGPoint, animated: Bool) {
        layoutIfNeeded()
        clip.scroll(to: clip.constrainBoundsRect(CGRect(origin: offset, size: clip.bounds.size)).origin)
        scroller.reflectScrolledClipView(clip)
    }

    /// Only ever set to put a small picture in the middle, which the clip view does.
    var contentInset = UIEdgeInsets.zero
    var adjustedContentInset: UIEdgeInsets { .zero }

    // MARK: Zoom

    var minimumZoomScale: CGFloat = 1 {
        didSet { scroller.minMagnification = minimumZoomScale }
    }
    var maximumZoomScale: CGFloat = 1 {
        didSet {
            scroller.maxMagnification = maximumZoomScale
            scroller.allowsMagnification = maximumZoomScale > minimumZoomScale
            clip.centers = scroller.allowsMagnification
        }
    }
    var zoomScale: CGFloat { scroller.magnification }

    func setZoomScale(_ scale: CGFloat, animated: Bool) {
        guard scroller.allowsMagnification else { return }
        (animated ? scroller.animator() : scroller).magnification = scale
        magnified()
    }

    func zoom(to rect: CGRect, animated: Bool) {
        (animated ? scroller.animator() : scroller).magnify(toFit: rect)
        magnified()
    }

    // MARK: Looks

    var isScrollEnabled: Bool {
        get { scroller.isScrollEnabled }
        set { scroller.isScrollEnabled = newValue }
    }
    var alwaysBounceVertical = false {
        didSet { scroller.verticalScrollElasticity = alwaysBounceVertical ? .allowed : .automatic }
    }
    var showsVerticalScrollIndicator = true {
        didSet { scroller.hasVerticalScroller = showsVerticalScrollIndicator }
    }
    var showsHorizontalScrollIndicator = true {
        didSet { scroller.hasHorizontalScroller = showsHorizontalScrollIndicator }
    }
}
