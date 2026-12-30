// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The Mac's view around a terminal page. The page draws, selects and scrolls by itself; this
// view takes the keyboard, so that typing goes to the runtime without passing through it.

import AppKit
import SwiftUI
import WebKit

extension HtermTerminalController {
    func applyWebViewSettings() {
        webView.allowsMagnification = false
    }
}

/// A web view that never takes the keyboard. A click in it still selects text.
final class TerminalWebView: WKWebView {
    var copyAction: (() -> Void)?
    var pasteAction: ((String) -> Void)?
    /// Only while the page's find bar is open, which types into the page itself.
    var takesKeyboard = false

    override var acceptsFirstResponder: Bool { takesKeyboard }

    /// WebKit makes its view first responder at each click in the page, and as the page gets the
    /// focus, without asking the above. Refusing would leave the window itself with the keyboard,
    /// and the keys typed until the terminal has it back would go nowhere. So the view takes it,
    /// keeps that from WebKit, and hands it on: at once if a key comes.
    override func becomeFirstResponder() -> Bool {
#if DEBUG
        HtermMacContainerView.note("the page takes the keyboard")
#endif
        guard !takesKeyboard else {
            webKitHasKeyboard = super.becomeFirstResponder()
            return webKitHasKeyboard
        }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window?.firstResponder === self, !self.takesKeyboard else { return }
            self.terminal?.requestKeyboardFocus()
        }
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard webKitHasKeyboard else { return true }
        webKitHasKeyboard = !super.resignFirstResponder()
        return !webKitHasKeyboard
    }

    override func keyDown(with event: NSEvent) {
        guard !webKitHasKeyboard, let terminal else { return super.keyDown(with: event) }
        terminal.requestKeyboardFocus()
        terminal.keyDown(with: event)
    }

    private var webKitHasKeyboard = false
    private var terminal: HtermMacContainerView? { superview as? HtermMacContainerView }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        (superview as? HtermMacContainerView)?.clickedInPage()
        super.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [("Copy", #selector(HtermMacContainerView.copy(_:))),
                                ("Paste", #selector(HtermMacContainerView.paste(_:))),
                                ("Select All", #selector(HtermMacContainerView.selectAll(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = superview
            menu.addItem(item)
        }
        return menu
    }
}

@MainActor
final class HtermMacContainerView: NSView, HtermTerminalDisplay {
    private let controller: HtermTerminalController

    private var inputCallback: ((String) -> Void)?
    private var pasteCallback: ((String) -> Void)?
    private var interruptCallback: (() -> Void)?
    private var suspendCallback: (() -> Void)?
    private var resizeCallback: ((Int, Int) -> Void)?
    private var loadStateCallback: ((Bool) -> Void)?
    private var attachCallback: ((HtermTerminalController) -> Void)?
    private var detachCallback: ((HtermTerminalController) -> Void)?
    private var tapCallback: (() -> Void)?

    private var onScreen = true
    private var isActive = true
    private var inWindow = false
    private var focusWaiting = false
    private var lastFocusToken = 0
    private var applicationCursor = false
    private var markedText = ""
    private let markedLabel = NSTextField(labelWithString: "")
    /// The cursor's cell in this view, as the page last said.
    private var cursorCell = NSRect(x: 8, y: 8, width: 8, height: 16)
    /// The self-test uses one of its own, so as to leave the user's alone.
    static var pasteboard = NSPasteboard.general

    init(controller: HtermTerminalController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        markedLabel.isHidden = true
        markedLabel.drawsBackground = true
        markedLabel.lineBreakMode = .byClipping
        // What has the keyboard, for VoiceOver; the screen's text is the page's, inside.
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Terminal")
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            center.addObserver(self, selector: #selector(windowKeyStatusChanged(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(focusRequested),
                           name: .terminalInputFocusRequested, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        if inWindow {
            detachCallback?(controller)
        }
    }

    // MARK: Updates from SwiftUI

    func update(from view: HtermTerminalView) {
        layer?.backgroundColor = view.backgroundColor.cgColor
        // Where the page hasn't drawn yet, as beside it while its window grows.
        controller.webView.underPageBackgroundColor = view.backgroundColor

        inputCallback = view.onInput
        pasteCallback = view.onPaste
        interruptCallback = view.onInterrupt
        suspendCallback = view.onSuspend
        resizeCallback = view.onResize
        loadStateCallback = view.onLoadStateChange
        attachCallback = view.onReady
        detachCallback = view.onDetach
        tapCallback = view.onTap

        controller.adoptCallbacks(from: self)

        let changed = view.isActive != isActive || view.isVisible != onScreen
        isActive = view.isActive
        onScreen = view.isVisible
        if changed {
            refreshPageFocus()
            showWebView()
            // Workspace shows several terminals, and the active one has the keyboard.
            if isActive && onScreen {
                requestKeyboardFocus()
            } else {
                focusWaiting = false
                if window?.firstResponder === self { window?.makeFirstResponder(nil) }
            }
        }
        markedLabel.font = view.font
        markedLabel.textColor = view.foregroundColor
        markedLabel.backgroundColor = view.backgroundColor
        controller.applyStyle(font: view.font, foreground: view.foregroundColor, background: view.backgroundColor)

        if view.focusToken != lastFocusToken {
            lastFocusToken = view.focusToken
            requestKeyboardFocus()
        }
    }

    // MARK: Showing the web view

    private func showWebView() {
        guard window != nil else { return }
        guard onScreen else {
            // A page nobody sees needn't draw.
            if controller.webView.superview === self { controller.webView.removeFromSuperview() }
            return
        }
        controller.bindDisplay(self)
        let web = controller.webView
        if web.superview !== self {
            web.removeFromSuperview()
            web.translatesAutoresizingMaskIntoConstraints = true
            web.frame = bounds
            web.autoresizingMask = [.width, .height]
            controller.applyWebViewSettings()
            addSubview(web)
            addSubview(markedLabel, positioned: .above, relativeTo: web)
            controller.scheduleGridMeasure()
        }
        reportHostSize()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            if !inWindow {
                inWindow = true
                attachCallback?(controller)
            }
            showWebView()
        } else if inWindow {
            inWindow = false
            controller.unbindDisplay(self)
            detachCallback?(controller)
        }
        refreshPageFocus()
        honourFocusRequest()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        reportHostSize()
    }

    /// A view that's off screen or empty says nothing, and the terminal keeps its size.
    private func reportHostSize() {
        guard onScreen, window != nil, !bounds.isEmpty, controller.webView.superview === self else { return }
        controller.noteHostSize(bounds.size)
    }

    // MARK: Calls from the controller

#if DEBUG
    /// How often input went to the program, so that the self-test sees a key that didn't.
    static var delivered = 0
    /// What happened lately to the keyboard, for the self-test to say when a key is lost.
    static var trace: [String] = []
    static func note(_ what: @autoclosure () -> String) {
        guard MacSelfTest.isRunning else { return }
        trace.append(String(format: "%.3f ", ProcessInfo.processInfo.systemUptime) + what())
        if trace.count > 60 { trace.removeFirst() }
    }
    static func name(_ responder: NSResponder?) -> String {
        responder.map { String(describing: type(of: $0)) } ?? "none"
    }
#endif

    func deliverInput(_ text: String) {
#if DEBUG
        Self.delivered += 1
#endif
        inputCallback?(text)
        controller.noteUserInput()
    }

    func deliverResize(columns: Int, rows: Int) {
        resizeCallback?(columns, rows)
    }

    func deliverLoadState(_ loaded: Bool) {
        loadStateCallback?(loaded)
    }

    func setApplicationCursor(_ enabled: Bool) {
        applicationCursor = enabled
    }

    func pageLoadStateChanged(_ loaded: Bool) {
        guard loaded else { return }
        reportHostSize()
        honourFocusRequest()
    }

    // The page scrolls itself here, and its own selection needs no menu put beside it.
    func applyPageScrollHeight(_ height: CGFloat) {}
    func applyPageScrollTop(_ top: CGFloat) {}
    func pageSelectionChanged(_ rect: CGRect?) {}

    // MARK: Focus

    override var acceptsFirstResponder: Bool { isActive }

    override func becomeFirstResponder() -> Bool {
#if DEBUG
        Self.note("terminal takes the keyboard")
#endif
        focusWaiting = false
        return true
    }

    override func resignFirstResponder() -> Bool {
#if DEBUG
        Self.note("terminal gives up the keyboard: " + MacSelfTest.callers())
#endif
        unmarkText()
        return true
    }

    func requestKeyboardFocus() {
        (controller.webView as? TerminalWebView)?.takesKeyboard = false
        focusWaiting = true
        honourFocusRequest()
    }

    private func honourFocusRequest() {
        guard focusWaiting, isActive, onScreen, let window, window.attachedSheet == nil else { return }
        if window.firstResponder === self || window.makeFirstResponder(self) {
            focusWaiting = false
        }
    }

    @objc private func focusRequested() {
        requestKeyboardFocus()
    }

    func refreshPageFocus() {
        controller.setPageFocused(window?.isKeyWindow == true && isActive && onScreen)
    }

    @objc private func windowKeyStatusChanged(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
#if DEBUG
        Self.note("window key \(window.isKeyWindow)")
#endif
        refreshPageFocus()
        honourFocusRequest()
    }

    fileprivate func clickedInPage() {
        requestKeyboardFocus()
        tapCallback?()
    }

    override func mouseDown(with event: NSEvent) {
        clickedInPage()
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
#if DEBUG
        Self.note("keyDown \(event.characters ?? ""), first responder \(Self.name(window?.firstResponder)), "
            + "source \(inputContext?.selectedKeyboardInputSource ?? "none"), marked \(hasMarkedText())")
#endif
        // WebKit hands on what the find bar had no use for, and that isn't for the program.
        guard window?.firstResponder === self else { return }
        guard !event.modifierFlags.contains(.command) else {
            super.keyDown(with: event)
            return
        }
        // An input method in the middle of a word has the first say on every key.
        if hasMarkedText() {
            interpret(event)
            return
        }
        switch TerminalKeyEncoder.action(for: event, applicationCursor: applicationCursor) {
        case .send(let text):
            deliverInput(text)
        case .interrupt:
            deliver(interruptCallback, orSend: "\u{03}")
        case .suspend:
            deliver(suspendCallback, orSend: "\u{1A}")
        case .scroll(let command):
            controller.perform(command)
        case .compose:
            interpret(event)
        }
    }

    private func deliver(_ callback: (() -> Void)?, orSend text: String) {
        guard let callback else {
            deliverInput(text)
            return
        }
        callback()
        controller.noteUserInput()
    }

    private func interpret(_ event: NSEvent) {
        interpretKeyEvents([event])
    }

    // The menu's Bigger is Command and +, which needs Shift on many keyboards. Take it without.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "=", window?.firstResponder === self {
            let appearance = TerminalTabManager.shared.selectedTab.appearanceSettings
            appearance.updatePointSize(appearance.pointSize + 1)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // Otherwise AppKit beeps for each key it finds no command for.
    override func doCommand(by selector: Selector) {}

    // MARK: Edit menu

    @objc func copy(_ sender: Any?) {
        controller.selectedText { text in
            guard let text else { return }
            Self.pasteboard.clearContents()
            Self.pasteboard.setString(text, forType: .string)
        }
    }

    @objc func paste(_ sender: Any?) {
        guard let text = Self.pasteboard.string(forType: .string), !text.isEmpty else { return }
        pasteCallback?(text)
        controller.noteUserInput()
    }

    override func selectAll(_ sender: Any?) {
        controller.perform(.selectAll)
    }

    func find() {
        guard let web = controller.webView as? TerminalWebView, web.superview === self else { return }
        window?.makeFirstResponder(self) // it may have it already, but not for WebKit
        web.takesKeyboard = true
        window?.makeFirstResponder(web)
        controller.perform(.find)
    }

    // MARK: Composed text

    /// What an input method has so far, drawn over the cursor. The program gets none of it until
    /// it's done.
    private func showMarkedText() {
        guard !markedText.isEmpty else {
            markedLabel.isHidden = true
            return
        }
        markedLabel.attributedStringValue = NSAttributedString(string: markedText, attributes: [
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .font: markedLabel.font ?? .monospacedSystemFont(ofSize: 14, weight: .regular),
            .foregroundColor: markedLabel.textColor ?? .textColor,
        ])
        placeMarkedText()
        markedLabel.isHidden = false
        controller.cursorCell { [weak self] cell in
            guard let self, let cell else { return }
            // The page counts down from the top.
            self.cursorCell = NSRect(x: cell.minX, y: self.bounds.height - cell.maxY, width: cell.width, height: cell.height)
            self.placeMarkedText()
            self.inputContext?.invalidateCharacterCoordinates()
        }
    }

    private func placeMarkedText() {
        let size = markedLabel.intrinsicContentSize
        let width = min(size.width, bounds.width)
        markedLabel.frame = NSRect(x: min(cursorCell.minX, bounds.width - width), y: cursorCell.minY,
                                   width: width, height: max(size.height, cursorCell.height))
    }
}

extension HtermMacContainerView: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(paste(_:)) {
            return Self.pasteboard.string(forType: .string) != nil
        }
        return true
    }
}

/// Dead keys, accents held down, dictation and input methods all arrive through this.
extension HtermMacContainerView: @preconcurrency NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        markedText = ""
        showMarkedText()
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        guard !text.isEmpty else { return }
        deliverInput(text.replacingOccurrences(of: "\n", with: "\r"))
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        markedText = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        showMarkedText()
    }

    func unmarkText() {
        markedText = ""
        showMarkedText()
        inputContext?.discardMarkedText()
    }

    func selectedRange() -> NSRange { NSRange(location: 0, length: 0) }

    func markedRange() -> NSRange {
        markedText.isEmpty ? NSRange(location: NSNotFound, length: 0)
                           : NSRange(location: 0, length: markedText.utf16.count)
    }

    func hasMarkedText() -> Bool { !markedText.isEmpty }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(cursorCell, to: nil))
    }

    func characterIndex(for point: NSPoint) -> Int { 0 }
}

/// Keys typed between the choice of a tab and the moment its terminal has the keyboard. SwiftUI brings the new
/// view some turns of the run loop later: until then the old tab has the keyboard, and then nobody. They wait
/// for the terminal rather than go to it by another way, because its input method may have a say in them.
@MainActor
enum KeysAhead {
    private static var waiting: [NSEvent] = []

    static var areWaiting: Bool { !waiting.isEmpty }

    static func start() {
        _ = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated { keep(event) ? nil : event }
        }
    }

    /// Whether the key waits. A shortcut doesn't, and none does in Workspace, where the keyboard can be with
    /// nobody for a reason.
    static func keep(_ event: NSEvent) -> Bool {
        guard let window = TerminalRootViewController.shared.mainWindow, event.window === window,
              window.attachedSheet == nil, TerminalTabManager.shared.keyRouter == nil,
              !event.modifierFlags.contains(.command),
              areWaiting || terminalIsToCome(in: window) else { return false }
        waiting.append(event)
        if waiting.count == 1 {
            DispatchQueue.main.async { deliver(in: window, tries: 150) }
        }
        return true
    }

    /// The keyboard is with another tab's terminal than the one in front, or with the window itself.
    private static func terminalIsToCome(in window: NSWindow) -> Bool {
        guard let page = TerminalTabManager.shared.selectedController?.webView else { return false }
        switch window.firstResponder {
        case let terminal as HtermMacContainerView: return terminal !== page.superview
        case let web as TerminalWebView: return web !== page
        case let holder: return holder === window
        }
    }

    private static func deliver(in window: NSWindow, tries: Int) {
        PscalMacAppDelegate.terminalInFront?.requestKeyboardFocus()
        guard terminalIsToCome(in: window) else {
            let keys = waiting
            waiting.removeAll()
            keys.forEach(window.sendEvent)
            return
        }
        guard tries > 0 else {
            waiting.removeAll()
            NSSound.beep()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { deliver(in: window, tries: tries - 1) }
    }
}

/// The terminal as SwiftUI sees it, with the same parameters as on iOS.
struct HtermTerminalView: NSViewRepresentable {
    let controller: HtermTerminalController
    let font: NSFont
    let foregroundColor: NSColor
    let backgroundColor: NSColor
    var focusToken: Int = 0
    var isVisible: Bool = true
    var isActive: Bool = true
    var onInput: ((String) -> Void)? = nil
    var onPaste: ((String) -> Void)? = nil
    var onInterrupt: (() -> Void)? = nil
    var onSuspend: (() -> Void)? = nil
    var onTap: (() -> Void)? = nil
    var onResize: ((Int, Int) -> Void)? = nil
    var onReady: ((HtermTerminalController) -> Void)? = nil
    var onDetach: ((HtermTerminalController) -> Void)? = nil
    var onLoadStateChange: ((Bool) -> Void)? = nil

    func makeNSView(context: Context) -> HtermMacContainerView {
        let container = HtermMacContainerView(controller: controller)
        container.update(from: self)
        return container
    }

    func updateNSView(_ nsView: HtermMacContainerView, context: Context) {
        nsView.update(from: self)
    }
}
