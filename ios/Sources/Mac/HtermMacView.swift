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

    override var acceptsFirstResponder: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        (superview as? HtermMacContainerView)?.clickedInPage()
        super.mouseDown(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        for (title, action) in [("Copy", #selector(HtermMacContainerView.copy(_:))),
                                ("Paste", #selector(HtermMacContainerView.paste(_:)))] {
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
    private var keyEventBeingInterpreted = false

    init(controller: HtermTerminalController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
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
        }
        controller.applyStyle(font: view.font, foreground: view.foregroundColor, background: view.backgroundColor)

        if view.focusToken != lastFocusToken {
            lastFocusToken = view.focusToken
            requestKeyboardFocus()
        }
    }

    // MARK: Showing the web view

    private func showWebView() {
        guard onScreen, window != nil else { return }
        controller.bindDisplay(self)
        let web = controller.webView
        if web.superview !== self {
            web.removeFromSuperview()
            web.translatesAutoresizingMaskIntoConstraints = true
            web.frame = bounds
            web.autoresizingMask = [.width, .height]
            controller.applyWebViewSettings()
            addSubview(web)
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

    func deliverInput(_ text: String) {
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
        focusWaiting = false
        return true
    }

    override func resignFirstResponder() -> Bool {
        unmarkText()
        return true
    }

    func requestKeyboardFocus() {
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
        keyEventBeingInterpreted = true
        interpretKeyEvents([event])
        keyEventBeingInterpreted = false
    }

    // Otherwise AppKit beeps for each key it finds no command for.
    override func doCommand(by selector: Selector) {}

    // MARK: Edit menu

    @objc func copy(_ sender: Any?) {
        controller.copySelection()
    }

    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        pasteCallback?(text)
        controller.noteUserInput()
    }
}

extension HtermMacContainerView: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(paste(_:)) {
            return NSPasteboard.general.string(forType: .string) != nil
        }
        return true
    }
}

/// Dead keys, accents held down, dictation and input methods all arrive through this.
extension HtermMacContainerView: @preconcurrency NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        markedText = ""
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        guard !text.isEmpty else { return }
        deliverInput(text.replacingOccurrences(of: "\n", with: "\r"))
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        markedText = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
    }

    func unmarkText() {
        markedText = ""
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
        // Where the page's cursor is isn't known here, so candidates open at the bottom left.
        return window.convertToScreen(convert(NSRect(x: 8, y: 8, width: 1, height: 16), to: nil))
    }

    func characterIndex(for point: NSPoint) -> Int { 0 }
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
