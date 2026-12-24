// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The native half of the iOS terminal. hterm draws inside a web view (the page is in
// TerminalWeb/). Keyboard input and pastes stay out of the page: a hidden native text view
// takes them and hands them to the runtime. Scrolling is split too: a native scroll view
// shows the indicator and takes the drag, and tells the page where to scroll.

import Foundation
import SwiftUI
import UIKit
import WebKit

extension HtermTerminalController {
    func applyWebViewSettings() {
        webView.isOpaque = false
        webView.backgroundColor = .clear
        let inner = webView.scrollView
        inner.isOpaque = false
        inner.backgroundColor = .clear
        inner.isScrollEnabled = false
        inner.bounces = false
        inner.delaysContentTouches = false
        inner.canCancelContentTouches = false
        inner.panGestureRecognizer.isEnabled = false
    }
}

/// A web view that routes the edit menu back to native, because the page must never paste for
/// itself: native decides on bracketed-paste wrapping.
final class TerminalWebView: WKWebView {
    var copyAction: (() -> Void)?
    var pasteAction: ((String) -> Void)?

    override var canBecomeFirstResponder: Bool { true }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(copy(_:)), #selector(cut(_:)), #selector(selectAll(_:)):
            return true
        case #selector(paste(_:)):
            return UIPasteboard.general.hasStrings
        default:
            return super.canPerformAction(action, withSender: sender)
        }
    }

    override func copy(_ sender: Any?) {
        if let copyAction {
            copyAction()
        } else {
            super.copy(sender)
        }
    }

    override func cut(_ sender: Any?) {
        if let copyAction {
            copyAction()
        } else {
            super.cut(sender)
        }
    }

    override func paste(_ sender: Any?) {
        guard let text = UIPasteboard.general.string, !text.isEmpty else { return }
        if let pasteAction {
            pasteAction(text)
        } else {
            super.paste(sender)
        }
    }
}

/// A scroll view whose content view doesn't scroll. The web view must fill the visible area and
/// stay put while the indicator and the offset behave as if something much taller were being
/// scrolled, so the content view's frame follows the offset.
///
/// This hooks the setters rather than `scrollViewDidScroll` so that it needs no say over
/// `delegate`, which stays an ordinary delegate: UIKit calls the delegate from inside the
/// `contentOffset` setter, and by then the content view has already moved.
private final class PinnedContentScrollView: UIScrollView {
    /// Assigning doesn't add it as a subview; that's up to the caller.
    var contentView: UIView? {
        didSet { contentBase = contentView?.frame.origin ?? .zero }
    }

    private var contentBase = CGPoint.zero

    override var contentOffset: CGPoint {
        get { super.contentOffset }
        set {
            pinContentView(atOffset: newValue)
            super.contentOffset = newValue
        }
    }

    override var bounds: CGRect {
        get { super.bounds }
        set {
            pinContentView(atOffset: newValue.origin)
            super.bounds = newValue
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pinContentView()
    }

    func pinContentView() {
        pinContentView(atOffset: contentOffset)
    }

    private func pinContentView(atOffset offset: CGPoint) {
        guard let contentView else { return }
        let origin = CGPoint(x: contentBase.x + offset.x, y: contentBase.y + offset.y)
        if contentView.frame.origin != origin {
            contentView.frame.origin = origin
        }
    }
}

/// Shows a terminal: the scroll view holding the web view, and the hidden text view that
/// takes the keyboard. Being on screen and having the keyboard are separate here, because
/// Workspace shows several terminals at once and at most one of them has the keyboard.
@MainActor
final class HtermTerminalContainerView: UIView, HtermTerminalDisplay, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private static let focusRetryDelay: TimeInterval = 1.05

    private let controller: HtermTerminalController
    private let scrollHost = PinnedContentScrollView()
    private let keyInput = TerminalKeyInputView()

    private var inputCallback: ((String) -> Void)?
    private var pasteCallback: ((String) -> Void)?
    private var resizeCallback: ((Int, Int) -> Void)?
    private var loadStateCallback: ((Bool) -> Void)?
    private var attachCallback: ((HtermTerminalController) -> Void)?
    private var detachCallback: ((HtermTerminalController) -> Void)?
    private var tapCallback: (() -> Void)?

    private var onScreen = true
    private var isActive = true
    private var displayed = false
    private var inWindow = false
    private var knownPageLoaded = false
    private var lastFocusToken = 0

    private var focusWaiting = false
    private var focusRetryQueued = false

    private var movingScrollForPage = false
    private var lastSelectionRect: CGRect?
    private var showedSelectionMenu = false
    private var lastWindowSize: CGSize?

    init(controller: HtermTerminalController) {
        self.controller = controller
        super.init(frame: .zero)
        isOpaque = false
        setUpScrollHost()
        setUpKeyInput()

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        addGestureRecognizer(tap)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowKeyStatusChanged(_:)),
                           name: UIWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(windowKeyStatusChanged(_:)),
                           name: UIWindow.didResignKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(applicationBecameActive),
                           name: UIApplication.didBecomeActiveNotification, object: nil)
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

    private func setUpScrollHost() {
        scrollHost.frame = bounds
        scrollHost.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollHost.bounces = false
        scrollHost.alwaysBounceVertical = false
        scrollHost.showsVerticalScrollIndicator = true
        scrollHost.showsHorizontalScrollIndicator = false
        scrollHost.delaysContentTouches = false
        scrollHost.canCancelContentTouches = false
        scrollHost.isOpaque = false
        scrollHost.backgroundColor = .clear
        scrollHost.clipsToBounds = true
        scrollHost.contentInsetAdjustmentBehavior = .never
        scrollHost.delegate = self
        addSubview(scrollHost)
    }

    private func setUpKeyInput() {
        keyInput.translatesAutoresizingMaskIntoConstraints = false
        keyInput.backgroundColor = .clear
        keyInput.textColor = .clear
        keyInput.tintColor = .clear
        keyInput.isScrollEnabled = false
        keyInput.text = ""
        keyInput.autocorrectionType = .no
        keyInput.autocapitalizationType = .none
        keyInput.spellCheckingType = .no
        keyInput.smartQuotesType = .no
        keyInput.smartInsertDeleteType = .no
        keyInput.smartDashesType = .no
        keyInput.keyboardAppearance = .dark
        keyInput.inputAssistantItem.leadingBarButtonGroups = []
        keyInput.inputAssistantItem.trailingBarButtonGroups = []
        // Until the first update says whether this terminal is the active one.
        keyInput.inputEnabled = false

        keyInput.onInput = { [weak self] text in
            self?.deliverInput(text)
        }
        keyInput.onPaste = { [weak self] text in
            self?.deliverPaste(text)
        }
        keyInput.onCopy = { [weak self] in
            self?.controller.copySelection()
        }
        keyInput.onCloseTab = {
            TerminalTabManager.shared.closeSelectedTab()
        }
        keyInput.onNewTab = {
            _ = TerminalTabManager.shared.openShellTab()
        }
        keyInput.onFocusChange = { [weak self] focused in
            self?.controller.setPageFocused(focused)
        }

        addSubview(keyInput)
        NSLayoutConstraint.activate([
            keyInput.leadingAnchor.constraint(equalTo: leadingAnchor),
            keyInput.bottomAnchor.constraint(equalTo: bottomAnchor),
            keyInput.widthAnchor.constraint(equalToConstant: 1),
            keyInput.heightAnchor.constraint(equalToConstant: 1),
        ])
    }

    // MARK: Updates from SwiftUI

    func update(from view: HtermTerminalView) {
        backgroundColor = view.backgroundColor

        inputCallback = view.onInput
        pasteCallback = view.onPaste
        resizeCallback = view.onResize
        loadStateCallback = view.onLoadStateChange
        attachCallback = view.onReady
        detachCallback = view.onDetach
        tapCallback = view.onTap
        // Handed over as they are: the key view has its own fallback when one of these is nil.
        keyInput.onInterrupt = view.onInterrupt
        keyInput.onSuspend = view.onSuspend

        controller.adoptCallbacks(from: self)
        controller.setEditActions(copy: { [weak self] in
            self?.controller.copySelection()
        }, paste: { [weak self] text in
            self?.deliverPaste(text)
        })

        applyPresentation(isVisible: view.isVisible, isActive: view.isActive)
        controller.applyStyle(font: view.font, foreground: view.foregroundColor, background: view.backgroundColor)
        pageLoadStateChanged(controller.isLoaded)

        if view.focusToken != lastFocusToken {
            lastFocusToken = view.focusToken
            requestKeyboardFocus()
        }
    }

    /// SwiftUI repeats these on every update, so only a change may do anything.
    private func applyPresentation(isVisible: Bool, isActive: Bool) {
        let activeChanged = isActive != self.isActive
        let visibleChanged = isVisible != onScreen
        self.isActive = isActive
        onScreen = isVisible
        keyInput.inputEnabled = isActive
        guard activeChanged || visibleChanged else { return }

        tabInitLog("HtermView[\(controller.instanceId)] visible=\(isVisible) active=\(isActive)")
        if activeChanged && !isActive {
            focusWaiting = false
            controller.setPageFocused(false)
        }
        if visibleChanged {
            refreshDisplayedState()
            reportHostSize()
        }
    }

    // MARK: Calls from the controller

    func deliverInput(_ text: String) {
        inputCallback?(text)
        controller.noteUserInput()
    }

    private func deliverPaste(_ text: String) {
        pasteCallback?(text)
        controller.noteUserInput()
    }

    func deliverResize(columns: Int, rows: Int) {
        resizeCallback?(columns, rows)
    }

    func deliverLoadState(_ loaded: Bool) {
        loadStateCallback?(loaded)
    }

    func setApplicationCursor(_ enabled: Bool) {
        keyInput.applicationCursorEnabled = enabled
    }

    func pageLoadStateChanged(_ loaded: Bool) {
        guard loaded != knownPageLoaded else { return }
        knownPageLoaded = loaded
        keyInput.inputEnabled = isActive
        guard loaded else { return }
        if displayed && !isHostingWebView {
            installWebView()
        }
        reportHostSize()
        honourFocusRequest()
    }

    /// Tells the controller this view's size, if it has one that counts. A real terminal keeps
    /// its size while its window is hidden, and so does this one: a view that's off screen, in
    /// no window or a hidden one, or without a size yet says nothing at all. Nor does a view in
    /// a backgrounded app, which the system lays out at other sizes to take its snapshots. Two
    /// views can show one terminal, and while one of them holds the page only that one counts.
    private func reportHostSize() {
        guard onScreen, let window, !window.isHidden, !scrollHost.bounds.isEmpty,
              isHostingWebView || controller.webView.superview == nil,
              UIApplication.shared.applicationState != .background else {
            return
        }
        controller.noteHostSize(scrollHost.bounds.size)
        let windowSize = window.bounds.size
        if let lastWindowSize, lastWindowSize != windowSize {
            controller.scheduleGridMeasure(after: HtermTerminalController.rotationSettleDelay)
        }
        lastWindowSize = windowSize
    }

    @objc private func applicationBecameActive() {
        reportHostSize()
    }

    // MARK: Showing the web view

    private var isHostingWebView: Bool {
        controller.webView.superview === scrollHost
    }

    /// Whether the web view belongs here. It stays out of a non-key window, but it doesn't wait
    /// for the page: WebKit may hold off loading a page whose view isn't in a window.
    private func refreshDisplayedState() {
        let shouldDisplay = onScreen && window?.isKeyWindow == true
        guard shouldDisplay != displayed else {
            // Another container that took this controller over has gone away again.
            if displayed && controller.webView.superview == nil {
                controller.bindDisplay(self)
                installWebView()
            }
            return
        }
        displayed = shouldDisplay
        if shouldDisplay {
            controller.bindDisplay(self)
            installWebView()
            honourFocusRequest()
        } else {
            if keyInput.isFirstResponder {
                _ = keyInput.resignFirstResponder()
            }
            removeWebView()
            // Another container may have taken this controller over by now.
            controller.unbindDisplay(self)
        }
    }

    private func installWebView() {
        let web = controller.webView
        tabInitLog("HtermView[\(controller.instanceId)] install")
        // The previous host must stop positioning it.
        (web.superview as? PinnedContentScrollView)?.contentView = nil
        web.removeFromSuperview()
        web.translatesAutoresizingMaskIntoConstraints = true
        // At the origin and not at `scrollHost.bounds`, whose origin is the scroll offset: the
        // scroll view adds the offset itself, and adding it twice puts the page out of sight.
        web.frame = CGRect(origin: .zero, size: scrollHost.bounds.size)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.applyWebViewSettings()
        scrollHost.contentView = web
        // Underneath, so that it can't cover the scroll indicator.
        scrollHost.insertSubview(web, at: 0)
        scrollHost.pinContentView()
        reportHostSize()
        // The way back from behind another window, an SDL one say, is one more thing to settle.
        controller.scheduleGridMeasure()
    }

    private func removeWebView() {
        guard isHostingWebView else { return }
        tabInitLog("HtermView[\(controller.instanceId)] uninstall")
        controller.webView.removeFromSuperview()
        scrollHost.contentView = nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if isHostingWebView {
            controller.webView.frame.size = scrollHost.bounds.size
            scrollHost.pinContentView()
        }
        reportHostSize()
        clampScrollOffset()
        refreshDisplayedState()
        trace("layout bounds=\(scrollHost.bounds) content=\(scrollHost.contentSize)")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            if !inWindow {
                inWindow = true
                tabInitLog("HtermView[\(controller.instanceId)] attach")
                attachCallback?(controller)
            }
        } else if inWindow {
            inWindow = false
            tabInitLog("HtermView[\(controller.instanceId)] detach")
            detachCallback?(controller)
        }
        refreshPageFocus()
        refreshDisplayedState()
        // Layout while it was out of a window said nothing, and none may follow now.
        reportHostSize()
        honourFocusRequest()
    }

    // MARK: Keyboard and focus

    /// Asks for the keyboard. Without the right to take it now, the request waits until
    /// something changes.
    func requestKeyboardFocus() {
        focusWaiting = true
        honourFocusRequest()
    }

    private func honourFocusRequest() {
        guard focusWaiting, mayTakeKeyboard else { return }
        if keyInput.isFirstResponder || keyInput.becomeFirstResponder() {
            focusWaiting = false
            return
        }
        guard !focusRetryQueued else { return }
        focusRetryQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusRetryDelay) { [weak self] in
            guard let self else { return }
            self.focusRetryQueued = false
            self.honourFocusRequest()
        }
    }

    private var mayTakeKeyboard: Bool {
        guard isActive, onScreen, let window,
              UIApplication.shared.applicationState == .active,
              pscalIOSSDLModeActive() == 0,
              !Self.sdlWindowIsShowing else {
            return false
        }
        // On iPad a terminal can join its window before that window is key, and nobody should
        // have to tap to get a keyboard then.
        return window.isKeyWindow || !Self.hasKeyWindow(in: window.windowScene, other: window)
    }

    private static var sdlWindowIsShowing: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .contains { window in
                guard !window.isHidden else { return false }
                let name = NSStringFromClass(type(of: window)).lowercased()
                return name.contains("sdl") && name.contains("window")
            }
    }

    private static func hasKeyWindow(in scene: UIWindowScene?, other window: UIWindow?) -> Bool {
        scene?.windows.contains { $0 !== window && $0.isKeyWindow } ?? false
    }

    /// Tells the page whether it counts as focused, which is more than having the keyboard: a
    /// terminal keeps a solid cursor even while its web view is not first responder.
    func refreshPageFocus() {
        let focused = window?.isKeyWindow == true && isActive && onScreen
        controller.setPageFocused(focused)
        if !focused && keyInput.isFirstResponder {
            _ = keyInput.resignFirstResponder()
        }
    }

    @objc private func windowKeyStatusChanged(_ notification: Notification) {
        guard let window, notification.object as? UIWindow === window else { return }
        // Key can drop away briefly with nothing else taking it. Tearing the terminal down for
        // that would make it flicker.
        if notification.name == UIWindow.didResignKeyNotification,
           UIApplication.shared.applicationState == .active,
           !Self.hasKeyWindow(in: window.windowScene, other: nil) {
            return
        }
        refreshPageFocus()
        refreshDisplayedState()
        // A window coming back from being hidden needn't lay out again to have changed size.
        reportHostSize()
    }

    @objc private func handleTap() {
        requestKeyboardFocus()
        tapCallback?()
    }

    // WebKit has tap recognisers of its own, and this one must not lose to them.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    // MARK: Selection menu

    func pageSelectionChanged(_ rect: CGRect?) {
        DispatchQueue.main.async { [weak self] in
            self?.updateSelectionMenu(for: rect)
        }
    }

    private func updateSelectionMenu(for rect: CGRect?) {
        let menu = UIMenuController.shared
        guard let rect else {
            guard showedSelectionMenu else { return }
            showedSelectionMenu = false
            lastSelectionRect = nil
            menu.hideMenu()
            if isActive {
                _ = keyInput.becomeFirstResponder()
            }
            return
        }
        if rect == lastSelectionRect && menu.isMenuVisible {
            return
        }
        let web = controller.webView
        if keyInput.isFirstResponder {
            _ = keyInput.resignFirstResponder()
        }
        _ = web.becomeFirstResponder()
        let grown = rect.insetBy(dx: -4, dy: -4)
        let clipped = grown.intersection(web.bounds)
        menu.showMenu(from: web, rect: clipped.isEmpty ? grown : clipped)
        lastSelectionRect = rect
        showedSelectionMenu = true
    }

    // MARK: Scroll sync

    func applyPageScrollHeight(_ height: CGFloat) {
        guard isHostingWebView else { return }
        let usable = (height.isFinite && height > 0) ? height : 0
        let width = scrollHost.bounds.width > 0 ? scrollHost.bounds.width : max(scrollHost.contentSize.width, 1)
        movingScrollForPage = true
        scrollHost.contentSize = CGSize(width: width, height: usable)
        movingScrollForPage = false
        clampScrollOffset()
        trace("page height \(usable)")
    }

    func applyPageScrollTop(_ top: CGFloat) {
        guard isHostingWebView, top.isFinite else { return }
        let limit = max(0, scrollHost.contentSize.height - scrollHost.bounds.height)
        let target = min(max(0, top), limit)
        guard abs(scrollHost.contentOffset.y - target) >= 0.5 else { return }
        moveScrollHostQuietly(to: CGPoint(x: scrollHost.contentOffset.x, y: target))
        trace("page top \(target)")
    }

    private func clampScrollOffset() {
        let offset = scrollHost.contentOffset
        let limitX = max(0, scrollHost.contentSize.width - scrollHost.bounds.width)
        let limitY = max(0, scrollHost.contentSize.height - scrollHost.bounds.height)
        let clamped = CGPoint(x: min(max(0, offset.x), limitX), y: min(max(0, offset.y), limitY))
        if abs(offset.x - clamped.x) < 0.5 && abs(offset.y - clamped.y) < 0.5 {
            scrollHost.pinContentView()
        } else {
            moveScrollHostQuietly(to: clamped)
        }
    }

    /// Moves the scroll view without telling the page, which is where the move came from or
    /// which has no need to hear about a clamp.
    private func moveScrollHostQuietly(to offset: CGPoint) {
        movingScrollForPage = true
        scrollHost.setContentOffset(offset, animated: false)
        movingScrollForPage = false
        scrollHost.pinContentView()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !movingScrollForPage else { return }
        trace("user scroll \(scrollView.contentOffset.y)")
        controller.movePageScrollTop(scrollView.contentOffset.y)
    }

    private func trace(_ message: @autoclosure () -> String) {
        guard HtermTerminalController.debugEnabled else { return }
        fputs("HtermView[\(controller.instanceId)] \(message())\n", stderr)
    }
}

/// The terminal as SwiftUI sees it. The controller given when the view is first created is the
/// one it keeps, whatever later updates pass.
struct HtermTerminalView: UIViewRepresentable {
    let controller: HtermTerminalController
    let font: UIFont
    let foregroundColor: UIColor
    let backgroundColor: UIColor
    var focusToken: Int = 0
    var isVisible: Bool = true
    var isActive: Bool = true
    var onInput: ((String) -> Void)? = nil
    var onPaste: ((String) -> Void)? = nil
    var onInterrupt: (() -> Void)? = nil
    var onSuspend: (() -> Void)? = nil
    /// A tap on the terminal, after it has taken the keyboard.
    var onTap: (() -> Void)? = nil
    var onResize: ((Int, Int) -> Void)? = nil
    var onReady: ((HtermTerminalController) -> Void)? = nil
    var onDetach: ((HtermTerminalController) -> Void)? = nil
    var onLoadStateChange: ((Bool) -> Void)? = nil

    func makeUIView(context: Context) -> HtermTerminalContainerView {
        let container = HtermTerminalContainerView(controller: controller)
        container.update(from: self)
        return container
    }

    func updateUIView(_ uiView: HtermTerminalContainerView, context: Context) {
        uiView.update(from: self)
    }
}
