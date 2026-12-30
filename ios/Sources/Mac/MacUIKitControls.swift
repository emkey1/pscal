// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The controls Workspace uses. See MacUIKitViews.

import AppKit

// MARK: - Control

class UIControl: UIView {
    struct Event: OptionSet {
        let rawValue: Int
        static let touchDown = Event(rawValue: 1)
        static let touchUpInside = Event(rawValue: 2)
        static let touchUpOutside = Event(rawValue: 4)
        static let touchCancel = Event(rawValue: 8)
        static let valueChanged = Event(rawValue: 16)
        static let editingChanged = Event(rawValue: 32)
    }

    struct State: OptionSet, Hashable {
        let rawValue: Int
        static let normal: State = []
        static let highlighted = State(rawValue: 1)
        static let disabled = State(rawValue: 2)
        static let selected = State(rawValue: 4)
    }

    private struct Binding {
        weak var target: AnyObject?
        let action: Selector
        let events: Event
    }
    private var bindings: [Binding] = []
    private var actions: [(UIAction, Event)] = []

    var isEnabled = true {
        didSet {
            setAccessibilityEnabled(isEnabled)
            stateChanged()
        }
    }
    var isSelected = false { didSet { stateChanged() } }
    var isHighlighted = false { didSet { stateChanged() } }
    private(set) var isTracking = false

    func stateChanged() { needsDisplay = true }

    func addTarget(_ target: AnyObject?, action: Selector, for events: Event) {
        bindings.append(Binding(target: target, action: action, events: events))
    }

    func addAction(_ action: UIAction, for events: Event) {
        actions.append((action, events))
    }

    func sendActions(for events: Event) {
        for binding in bindings where !binding.events.isDisjoint(with: events) {
            if let target = binding.target {
                NSApp.sendAction(binding.action, to: target, from: self)
            }
        }
        for (action, wanted) in actions where !wanted.isDisjoint(with: events) {
            action.handler(action)
        }
    }

    // MARK: The mouse

    override func mouseDown(with event: NSEvent) {
        guard isEnabled else { return }
        isTracking = true
        isHighlighted = true
        beginTracking(at: convert(event.locationInWindow, from: nil))
        sendActions(for: .touchDown)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTracking else { return }
        let point = convert(event.locationInWindow, from: nil)
        let inside = bounds.insetBy(dx: -8, dy: -8).contains(point)
        if inside != isHighlighted { isHighlighted = inside }
        continueTracking(at: point)
    }

    override func mouseUp(with event: NSEvent) {
        guard isTracking else { return }
        let inside = bounds.insetBy(dx: -8, dy: -8).contains(convert(event.locationInWindow, from: nil))
        isTracking = false
        isHighlighted = false
        sendActions(for: inside ? .touchUpInside : .touchUpOutside)
    }

    /// Something else has taken this press, such as a menu for holding the button down.
    func cancelTracking() {
        guard isTracking else { return }
        isTracking = false
        isHighlighted = false
        sendActions(for: .touchCancel)
    }

    func beginTracking(at point: CGPoint) {}
    func continueTracking(at point: CGPoint) {}

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled else { return false }
        sendActions(for: .touchUpInside)
        return true
    }
}

// MARK: - Buttons

class UIButton: UIControl {
    enum ButtonType { case system, custom }
    enum HorizontalAlignment { case center, left, right, leading, trailing, fill }

    private let type: ButtonType
    private let label = UILabel()
    private let picture = UIImageView()
    private var titles: [State: String] = [:]
    private var attributedTitles: [State: NSAttributedString] = [:]
    private var titleColors: [State: UIColor] = [:]
    private var images: [State: UIImage] = [:]

    var titleLabel: UILabel? { label }
    var imageView: UIImageView? { picture }
    var contentEdgeInsets = UIEdgeInsets.zero { didSet { contentChanged() } }
    var titleEdgeInsets = UIEdgeInsets.zero { didSet { contentChanged() } }
    var contentHorizontalAlignment = HorizontalAlignment.center { didSet { needsLayout = true } }

    init(type: ButtonType) {
        self.type = type
        super.init(frame: .zero)
        build()
    }

    override init(frame: CGRect) {
        type = .custom
        super.init(frame: frame)
        build()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private func build() {
        label.font = .systemFont(ofSize: 15)
        label.setAccessibilityElement(false)
        addSubview(picture)
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        refresh()
    }

    // MARK: What it says

    func setTitle(_ title: String?, for state: State) {
        titles[state] = title
        attributedTitles[state] = nil
        refresh()
    }
    func title(for state: State) -> String? { titles[state] }

    func setAttributedTitle(_ title: NSAttributedString?, for state: State) {
        attributedTitles[state] = title
        refresh()
    }

    func setTitleColor(_ color: UIColor?, for state: State) {
        titleColors[state] = color
        refresh()
    }

    func setImage(_ image: UIImage?, for state: State) {
        images[state] = image
        refresh()
    }

    private var state: State {
        if !isEnabled { return .disabled }
        if isSelected { return .selected }
        return isHighlighted ? .highlighted : .normal
    }

    override func stateChanged() { refresh() }

    override func tintColorDidChange() {
        super.tintColorDidChange()
        refresh()
    }

    private func refresh() {
        let state = self.state
        if let attributed = attributedTitles[state] ?? attributedTitles[.normal] {
            if label.attributedText != attributed { label.attributedText = attributed }
        } else {
            let title = titles[state] ?? titles[.normal]
            if label.text != title { label.text = title }
            label.textColor = titleColors[state] ?? titleColors[.normal] ?? (type == .system ? tintColor : .labelColor)
        }
        let image = images[state] ?? images[.normal]
        if picture.image !== image { picture.image = image }
        picture.isHidden = image == nil
        let faded: CGFloat = !isEnabled ? 0.35 : (isHighlighted && type == .system ? 0.4 : 1)
        label.alphaValue = titleColors[.disabled] != nil && !isEnabled ? 1 : faded
        picture.alphaValue = faded
        contentChanged()
    }

    override func accessibilityLabel() -> String? {
        super.accessibilityLabel() ?? label.text
    }

    // MARK: Layout

    private func contentChanged() {
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    private func labelSize(width: CGFloat) -> CGSize {
        label.textSize(width: label.numberOfLines == 1 ? 0 : width)
    }

    override var intrinsicContentSize: CGSize {
        let room = bounds.width - contentEdgeInsets.left - contentEdgeInsets.right
        let text = labelSize(width: max(0, room))
        let image = picture.image?.size ?? .zero
        let height = max(text.height, image.height, label.text?.isEmpty == false ? ceil(label.font.lineHeight) : 0)
        return CGSize(width: labelSize(width: 0).width + image.width + contentEdgeInsets.left + contentEdgeInsets.right,
                      height: height + contentEdgeInsets.top + contentEdgeInsets.bottom)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let before = frame.width
        super.setFrameSize(newSize)
        if label.numberOfLines != 1, abs(before - newSize.width) > 0.5 { invalidateIntrinsicContentSize() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let area = bounds.inset(by: contentEdgeInsets).inset(by: titleEdgeInsets)
        let image = picture.image?.size ?? .zero
        var text = labelSize(width: max(0, area.width - image.width))
        text.width = min(text.width, max(0, area.width - image.width))
        let total = image.width + text.width
        let x: CGFloat
        switch contentHorizontalAlignment {
        case .left, .leading, .fill: x = area.minX
        case .right, .trailing: x = area.maxX - total
        case .center: x = area.minX + (area.width - total) / 2
        }
        picture.frame = CGRect(x: x, y: area.midY - image.height / 2, width: image.width, height: image.height)
        let height = min(text.height, max(area.height, 0))
        label.frame = CGRect(x: x + image.width, y: (area.midY - height / 2).rounded(), width: text.width, height: height)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        super.hitTest(point) == nil ? nil : self
    }

    // MARK: Its menu

    /// A right click shows it in any case.
    var showsMenuAsPrimaryAction = false

    private func showMenu() {
        guard let menu, isEnabled else { return }
        afterThisEvent { [weak self] in
            guard let self, self.window != nil else { return }
            menu.popUp(positioning: nil, at: CGPoint(x: 0, y: self.bounds.maxY + 4), in: self)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if showsMenuAsPrimaryAction {
            showMenu()
        } else {
            super.mouseDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        guard showsMenuAsPrimaryAction else { return super.accessibilityPerformPress() }
        showMenu()
        return true
    }
}

/// Runs outside the main queue: a menu runs until it's closed, and from a block on the queue it
/// would hold up everything else there, a terminal's output included.
func afterThisEvent(_ work: @escaping @MainActor () -> Void) {
    RunLoop.main.perform(inModes: [.common]) {
        MainActor.assumeIsolated(work)
    }
}

// MARK: - Slider

final class UISlider: UIControl {
    var minimumValue: Float = 0 { didSet { needsDisplay = true } }
    var maximumValue: Float = 1 { didSet { needsDisplay = true } }
    var value: Float = 0 {
        didSet {
            value = min(max(value, minimumValue), maximumValue)
            needsDisplay = true
        }
    }
    var isContinuous = true
    /// Upright, with the most at the top.
    var isVertical = false { didSet { invalidateIntrinsicContentSize() } }
    var minimumTrackTintColor: UIColor? { didSet { needsDisplay = true } }
    var maximumTrackTintColor: UIColor? { didSet { needsDisplay = true } }

    private let knob: CGFloat = 16

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentMode = .redraw
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: CGSize {
        isVertical ? CGSize(width: 24, height: UIView.noIntrinsicMetric) : CGSize(width: UIView.noIntrinsicMetric, height: 24)
    }

    private var fraction: CGFloat {
        maximumValue > minimumValue ? CGFloat((value - minimumValue) / (maximumValue - minimumValue)) : 0
    }

    override func draw(_ rect: CGRect) {
        let along = (isVertical ? bounds.height : bounds.width) - knob
        guard along > 0 else { return }
        let middle = knob / 2 + along * (isVertical ? 1 - fraction : fraction)
        let track = isVertical ? CGRect(x: bounds.midX - 2, y: knob / 2, width: 4, height: along)
                               : CGRect(x: knob / 2, y: bounds.midY - 2, width: along, height: 4)
        let filled = isVertical ? CGRect(x: track.minX, y: middle, width: 4, height: track.maxY - middle)
                                : CGRect(x: track.minX, y: track.minY, width: middle - track.minX, height: 4)
        let faded: CGFloat = isEnabled ? 1 : 0.4
        (maximumTrackTintColor ?? .tertiaryLabelColor).withAlphaComponent(faded * 0.6).setFill()
        UIBezierPath(roundedRect: track, cornerRadius: 2).fill()
        (minimumTrackTintColor ?? tintColor).withAlphaComponent(faded).setFill()
        UIBezierPath(roundedRect: filled, cornerRadius: 2).fill()
        let center = isVertical ? CGPoint(x: bounds.midX, y: middle) : CGPoint(x: middle, y: bounds.midY)
        let circle = CGRect(x: center.x - knob / 2, y: center.y - knob / 2, width: knob, height: knob)
        NSColor.black.withAlphaComponent(0.25).setFill()
        UIBezierPath(ovalIn: circle).fill()
        NSColor.white.withAlphaComponent(isEnabled ? 1 : 0.7).setFill()
        UIBezierPath(ovalIn: circle.insetBy(dx: 0.75, dy: 0.75)).fill()
    }

    private func follow(_ point: CGPoint) {
        let along = (isVertical ? bounds.height : bounds.width) - knob
        guard along > 0 else { return }
        let part = ((isVertical ? bounds.height - point.y : point.x) - knob / 2) / along
        set(minimumValue + Float(min(max(part, 0), 1)) * (maximumValue - minimumValue), tell: isContinuous)
    }

    private func set(_ new: Float, tell: Bool) {
        guard new != value else { return }
        value = new
        if tell { sendActions(for: .valueChanged) }
    }

    override func beginTracking(at point: CGPoint) {
        // After the touch-down event, which some listeners need first.
        let start = point
        DispatchQueue.main.async { [weak self] in
            if self?.isTracking == true { self?.follow(start) }
        }
    }
    override func continueTracking(at point: CGPoint) { follow(point) }

    override func accessibilityValue() -> Any? { NSNumber(value: value) }
    override func accessibilityMinValue() -> Any? { NSNumber(value: minimumValue) }
    override func accessibilityMaxValue() -> Any? { NSNumber(value: maximumValue) }
    override func accessibilityPerformIncrement() -> Bool { step(1) }
    override func accessibilityPerformDecrement() -> Bool { step(-1) }
    private func step(_ direction: Float) -> Bool {
        set(min(max(value + direction * (maximumValue - minimumValue) / 20, minimumValue), maximumValue), tell: true)
        sendActions(for: .touchUpInside)
        return true
    }
}

// MARK: - AppKit's own controls, inside a view

final class UISwitch: UIControl {
    private let control = NSSwitch()
    var onTintColor: UIColor?

    override init(frame: CGRect) {
        super.init(frame: frame)
        fill(with: control)
        control.target = self
        control.action = #selector(flipped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var isOn: Bool {
        get { control.state == .on }
        set { control.state = newValue ? .on : .off }
    }
    override func stateChanged() { control.isEnabled = isEnabled }
    override var accessibilityLabel: String? { didSet { control.setAccessibilityLabel(accessibilityLabel) } }
    override var accessibilityIdentifier: String? { didSet { control.setAccessibilityIdentifier(accessibilityIdentifier) } }
    @objc private func flipped() { sendActions(for: .valueChanged) }
}

final class UISegmentedControl: UIControl {
    private let control: NSSegmentedControl

    init(items: [String]) {
        control = NSSegmentedControl(labels: items, trackingMode: .selectOne, target: nil, action: nil)
        super.init(frame: .zero)
        control.segmentDistribution = .fillEqually
        fill(with: control)
        control.target = self
        control.action = #selector(chosen)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var selectedSegmentIndex: Int {
        get { control.selectedSegment }
        set { control.selectedSegment = newValue }
    }
    var selectedSegmentTintColor: UIColor? { didSet { control.selectedSegmentBezelColor = selectedSegmentTintColor } }
    /// AppKit picks colours that read on its own bezel.
    func setTitleTextAttributes(_ attributes: [NSAttributedString.Key: Any]?, for state: State) {}
    override var accessibilityIdentifier: String? { didSet { control.setAccessibilityIdentifier(accessibilityIdentifier) } }
    @objc private func chosen() { sendActions(for: .valueChanged) }
}

extension UIView {
    func fill(with view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: topAnchor),
            view.bottomAnchor.constraint(equalTo: bottomAnchor),
            view.leadingAnchor.constraint(equalTo: leadingAnchor),
            view.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }
}

final class UIActivityIndicatorView: UIView {
    enum Style { case medium, large }
    private let spinner = NSProgressIndicator()

    init(style: Style) {
        super.init(frame: .zero)
        spinner.style = .spinning
        spinner.controlSize = style == .medium ? .small : .regular
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var color: UIColor?
    override var intrinsicContentSize: CGSize { spinner.intrinsicContentSize }
    func startAnimating() { spinner.startAnimation(nil) }
    func stopAnimating() { spinner.stopAnimation(nil) }
}

final class UIProgressView: UIView {
    enum Style { case `default`, bar }
    var progress: Float = 0 {
        didSet {
            setAccessibilityValue(NSNumber(value: progress))
            needsDisplay = true
        }
    }
    var progressTintColor: UIColor? { didSet { needsDisplay = true } }
    var trackTintColor: UIColor? { didSet { needsDisplay = true } }

    init(progressViewStyle: Style) {
        super.init(frame: .zero)
        contentMode = .redraw
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func setProgress(_ value: Float, animated: Bool) {
        progress = min(max(value, 0), 1)
    }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: (4 * transform.d).rounded()) }

    override func draw(_ rect: CGRect) {
        (trackTintColor ?? .tertiaryLabelColor).setFill()
        UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).fill()
        guard progress > 0 else { return }
        (progressTintColor ?? tintColor).setFill()
        let width = max(bounds.height, bounds.width * CGFloat(progress))
        UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: width, height: bounds.height), cornerRadius: bounds.height / 2).fill()
    }
}

// MARK: - Text

enum UITextAutocapitalizationType { case none, words, sentences }
enum UITextAutocorrectionType { case `default`, no, yes }
enum UITextSpellCheckingType { case `default`, no, yes }
enum UITextSmartQuotesType { case `default`, no, yes }
enum UITextSmartDashesType { case `default`, no, yes }
enum UITextSmartInsertDeleteType { case `default`, no, yes }
enum UIKeyboardType { case `default`, URL, numberPad }
enum UIReturnKeyType { case `default`, go, done, search }

@MainActor
@objc protocol UITextFieldDelegate: AnyObject {
    @objc optional func textFieldShouldReturn(_ textField: UITextField) -> Bool
    @objc optional func textFieldDidBeginEditing(_ textField: UITextField)
    @objc optional func textFieldDidEndEditing(_ textField: UITextField)
}

final class UITextField: UIControl, NSTextFieldDelegate {
    enum ViewMode { case never, whileEditing, always }

    let field: NSTextField
    weak var delegate: UITextFieldDelegate?
    // Said for the keyboard on the screen. The field corrects nothing in any case.
    var autocapitalizationType = UITextAutocapitalizationType.sentences
    var autocorrectionType = UITextAutocorrectionType.default
    var spellCheckingType = UITextSpellCheckingType.default
    var smartQuotesType = UITextSmartQuotesType.default
    var smartDashesType = UITextSmartDashesType.default
    var smartInsertDeleteType = UITextSmartInsertDeleteType.default
    var keyboardType = UIKeyboardType.default
    var returnKeyType = UIReturnKeyType.default
    var clearButtonMode = ViewMode.never

    init(frame: CGRect, bezeled: Bool) {
        field = NSTextField()
        super.init(frame: frame)
        field.isBezeled = bezeled
        if !bezeled {
            field.isBordered = false
            field.drawsBackground = false
            field.focusRingType = .none
        }
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.lineBreakMode = .byTruncatingTail
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor),
            field.trailingAnchor.constraint(equalTo: trailingAnchor),
            field.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    override convenience init(frame: CGRect) {
        self.init(frame: frame, bezeled: false)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: field.intrinsicContentSize.height) }

    var text: String? {
        get { field.stringValue }
        set { field.stringValue = newValue ?? "" }
    }
    var placeholder: String? {
        get { field.placeholderString }
        set { field.placeholderString = newValue }
    }
    var attributedPlaceholder: NSAttributedString? {
        get { field.placeholderAttributedString }
        set { field.placeholderAttributedString = newValue }
    }
    var font: UIFont? {
        get { field.font }
        set { field.font = newValue }
    }
    var textColor: UIColor? {
        get { field.textColor }
        set { field.textColor = newValue }
    }
    // The field's cell is what VoiceOver meets.
    override var accessibilityLabel: String? {
        didSet {
            field.setAccessibilityLabel(accessibilityLabel)
            field.cell?.setAccessibilityLabel(accessibilityLabel)
        }
    }
    override var accessibilityIdentifier: String? { didSet { field.setAccessibilityIdentifier(accessibilityIdentifier) } }

    override var canBecomeFirstResponder: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override var isFirstResponder: Bool { field.currentEditor() != nil }
    @discardableResult override func becomeFirstResponder() -> Bool { isFirstResponder || window?.makeFirstResponder(field) == true }
    @discardableResult override func resignFirstResponder() -> Bool { !isFirstResponder || window?.makeFirstResponder(nil) == true }
    override func selectAll(_ sender: Any?) { field.selectText(sender) }

    override func mouseDown(with event: NSEvent) { becomeFirstResponder() }

    func controlTextDidBeginEditing(_ notification: Notification) { delegate?.textFieldDidBeginEditing?(self) }
    func controlTextDidEndEditing(_ notification: Notification) { delegate?.textFieldDidEndEditing?(self) }
    func controlTextDidChange(_ notification: Notification) { sendActions(for: .editingChanged) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.insertNewline(_:)), let answer = delegate?.textFieldShouldReturn?(self) else { return false }
        _ = answer
        return true
    }
}

enum UITextItemInteraction { case invokeDefaultAction, presentActions, preview }
struct UIDataDetectorTypes: OptionSet { let rawValue: Int }

@MainActor
protocol UITextViewDelegate: UIScrollViewDelegate {
    func textViewDidChange(_ textView: UITextView)
    func textViewDidChangeSelection(_ textView: UITextView)
    func textView(_ textView: UITextView, shouldInteractWith url: URL, in characterRange: NSRange, interaction: UITextItemInteraction) -> Bool
}

extension UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) {}
    func textViewDidChangeSelection(_ textView: UITextView) {}
    func textView(_ textView: UITextView, shouldInteractWith url: URL, in characterRange: NSRange, interaction: UITextItemInteraction) -> Bool { true }
}

/// On TextKit 1, whose layout manager MotePad's line numbers read.
final class UITextView: UIScrollView, NSTextViewDelegate {
    let editor: NSTextView
    let textStorage = NSTextStorage()
    let layoutManager = NSLayoutManager()
    let textContainer = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
    private let undo = UndoManager()

    var autocapitalizationType = UITextAutocapitalizationType.sentences
    var autocorrectionType = UITextAutocorrectionType.default
    var spellCheckingType = UITextSpellCheckingType.default
    var smartQuotesType = UITextSmartQuotesType.default
    var smartDashesType = UITextSmartDashesType.default
    var dataDetectorTypes: UIDataDetectorTypes = []
    var isFindInteractionEnabled = false

    override init(frame: CGRect) {
        textStorage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(textContainer)
        textContainer.widthTracksTextView = true
        editor = NSTextView(frame: CGRect(origin: .zero, size: frame.size), textContainer: textContainer)
        super.init(frame: frame)
        editor.minSize = .zero
        editor.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.isVerticallyResizable = true
        editor.isHorizontallyResizable = false
        editor.autoresizingMask = [.width]
        editor.drawsBackground = false
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        editor.usesFindBar = true
        editor.isIncrementalSearchingEnabled = true
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isAutomaticLinkDetectionEnabled = false
        editor.isAutomaticDataDetectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = false
        editor.delegate = self
    }

    convenience init(usingTextLayoutManager: Bool) {
        self.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override var ownDocument: NSView? { editor }
    override weak var delegate: UIScrollViewDelegate? { didSet { textDelegate = delegate as? UITextViewDelegate } }
    private weak var textDelegate: UITextViewDelegate?

    // MARK: What it holds

    var text: String! {
        get { textStorage.string }
        set { replace(with: NSAttributedString(string: newValue ?? "", attributes: attributes)) }
    }
    var attributedText: NSAttributedString! {
        get { textStorage }
        set { replace(with: newValue ?? NSAttributedString()) }
    }

    private func replace(with text: NSAttributedString) {
        let place = editor.selectedRange()
        textStorage.setAttributedString(text)
        editor.typingAttributes = attributes
        editor.setSelectedRange(NSRange(location: min(place.location, text.length), length: 0))
    }

    private var attributes: [NSAttributedString.Key: Any] {
        [.font: font ?? .systemFont(ofSize: 12), .foregroundColor: textColor ?? .labelColor]
    }

    private var ownFont: UIFont?
    var font: UIFont? {
        get { ownFont }
        set {
            guard ownFont != newValue else { return }
            ownFont = newValue
            editor.font = newValue
            editor.typingAttributes = attributes
        }
    }
    private var ownColor: UIColor?
    var textColor: UIColor? {
        get { ownColor }
        set {
            ownColor = newValue
            editor.textColor = newValue
            editor.insertionPointColor = newValue ?? .labelColor
            editor.typingAttributes = attributes
        }
    }
    override func tintColorDidChange() {
        super.tintColorDidChange()
        editor.insertionPointColor = tintColor
    }
    var linkTextAttributes: [NSAttributedString.Key: Any] {
        get { editor.linkTextAttributes ?? [:] }
        set { editor.linkTextAttributes = newValue.merging([.cursor: NSCursor.pointingHand]) { $1 } }
    }
    var isEditable: Bool {
        get { editor.isEditable }
        set { editor.isEditable = newValue }
    }
    var isSelectable: Bool {
        get { editor.isSelectable }
        set { editor.isSelectable = newValue }
    }
    var textContainerInset = UIEdgeInsets.zero {
        didSet { editor.textContainerInset = CGSize(width: textContainerInset.left, height: textContainerInset.top) }
    }
    override var accessibilityIdentifier: String? { didSet { editor.setAccessibilityIdentifier(accessibilityIdentifier) } }
    override var accessibilityLabel: String? { didSet { editor.setAccessibilityLabel(accessibilityLabel) } }

    /// Or each line runs on to the right, as far as it goes.
    var wrapsLines = true {
        didSet {
            editor.isHorizontallyResizable = !wrapsLines
            editor.autoresizingMask = wrapsLines ? [.width] : []
            textContainer.widthTracksTextView = wrapsLines
            let room = scroller.contentSize.width
            if wrapsLines { editor.setFrameSize(CGSize(width: room, height: editor.frame.height)) }
            textContainer.size = CGSize(width: wrapsLines ? max(0, room - 2 * textContainerInset.left) : 1.0e7,
                                        height: .greatestFiniteMagnitude)
            editor.sizeToFit()
        }
    }

    // MARK: Editing

    var selectedRange: NSRange {
        get { editor.selectedRange() }
        set { editor.setSelectedRange(newValue) }
    }
    func scrollRangeToVisible(_ range: NSRange) { editor.scrollRangeToVisible(range) }
    /// Goes in as typing does, so that it can be undone and the delegate hears of it.
    func insertText(_ text: String) { editor.insertText(text, replacementRange: editor.selectedRange()) }
    func deleteBackward() { editor.deleteBackward(nil) }
    @objc func cut(_ sender: Any?) { editor.cut(sender) }
    @objc func copy(_ sender: Any?) { editor.copy(sender) }
    @objc func paste(_ sender: Any?) { editor.pasteAsPlainText(sender) }
    override func selectAll(_ sender: Any?) { editor.selectAll(sender) }
    override var undoManager: UndoManager? { undo }

    override var canBecomeFirstResponder: Bool { true }
    override var acceptsFirstResponder: Bool { false }
    override var isFirstResponder: Bool { window?.firstResponder === editor }
    @discardableResult override func becomeFirstResponder() -> Bool { isFirstResponder || window?.makeFirstResponder(editor) == true }
    @discardableResult override func resignFirstResponder() -> Bool { !isFirstResponder || window?.makeFirstResponder(nil) == true }

    struct FindInteraction {
        let editor: NSTextView
        @MainActor func presentFindNavigator(showingReplace: Bool) {
            let item = NSMenuItem()
            item.tag = (showingReplace ? NSTextFinder.Action.showReplaceInterface : .showFindInterface).rawValue
            editor.window?.makeFirstResponder(editor)
            editor.performTextFinderAction(item)
        }
    }
    var findInteraction: FindInteraction? { FindInteraction(editor: editor) }

    func undoManager(for view: NSTextView) -> UndoManager? { undo }
    func textDidChange(_ notification: Notification) { textDelegate?.textViewDidChange(self) }
    func textViewDidChangeSelection(_ notification: Notification) { textDelegate?.textViewDidChangeSelection(self) }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL ?? (link as? String).flatMap(URL.init(string:)) else { return true }
        return textDelegate?.textView(self, shouldInteractWith: url, in: NSRange(location: charIndex, length: 1),
                                      interaction: .invokeDefaultAction) != true
    }
}
