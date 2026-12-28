// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// One terminal page (TerminalWeb/) in one web view, shared by the iOS app and the Mac app.
// The view around it is each platform's own: HtermTerminalView.swift on iOS,
// HtermMacView.swift on the Mac.

import Foundation
import SwiftUI
import WebKit

extension Notification.Name {
    /// A program asked for the terminal's size to be put right (`reset`). userInfo "sessionId".
    static let terminalSizeRefreshRequested = Notification.Name("terminalSizeRefreshRequested")
    /// The terminal in front is to take the keyboard.
    static let terminalInputFocusRequested = Notification.Name("terminalInputFocusRequested")
}

/// Called from C, on any thread: the session's terminal is to be measured again, and its size
/// told to the runtime even if this view has told it the same before.
@_cdecl("pscalRuntimeRefreshTerminalSizeForSession")
func pscalRuntimeRefreshTerminalSizeForSession(_ sessionId: UInt64) {
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: .terminalSizeRefreshRequested,
                                        object: nil,
                                        userInfo: ["sessionId": sessionId])
    }
}

private struct TerminalGrid: Equatable {
    let columns: Int
    let rows: Int

    init(columns: Int, rows: Int) {
        self.columns = columns
        self.rows = rows
    }

    /// Reads what the page reports, `{columns, rows}` or `[columns, rows]`. A grid with an
    /// empty side counts as no answer.
    init?(pageValue: Any?) {
        let first: NSNumber?
        let second: NSNumber?
        if let object = pageValue as? [String: Any] {
            first = object["columns"] as? NSNumber
            second = object["rows"] as? NSNumber
        } else if let pair = pageValue as? [NSNumber], pair.count == 2 {
            first = pair[0]
            second = pair[1]
        } else {
            return nil
        }
        guard let columns = first?.intValue, let rows = second?.intValue, columns > 0, rows > 0 else {
            return nil
        }
        self.init(columns: columns, rows: rows)
    }
}

/// Output on its way to the page, oldest first. Kept as a list of the chunks it arrived in so
/// that taking from the front never moves what's behind it.
private struct OutputBacklog {
    private var chunks: [Data] = []
    private var head = 0
    private(set) var byteCount = 0

    var isEmpty: Bool { byteCount == 0 }

    mutating func append(_ data: Data) {
        guard !data.isEmpty else { return }
        chunks.append(data)
        byteCount += data.count
    }

    /// Drops the oldest bytes until no more than `limit` remain. Returns whether any went.
    mutating func trim(toAtMost limit: Int) -> Bool {
        guard byteCount > limit else { return false }
        var excess = byteCount - limit
        byteCount = limit
        while excess > 0 {
            let oldest = chunks[head]
            if oldest.count <= excess {
                excess -= oldest.count
                chunks[head] = Data()
                head += 1
            } else {
                chunks[head] = oldest.dropFirst(excess)
                excess = 0
            }
        }
        compact()
        return true
    }

    mutating func take(upTo maxBytes: Int) -> Data {
        var taken = Data()
        taken.reserveCapacity(min(maxBytes, byteCount))
        while taken.count < maxBytes, head < chunks.count {
            let room = maxBytes - taken.count
            let oldest = chunks[head]
            if oldest.count <= room {
                taken.append(oldest)
                chunks[head] = Data()
                head += 1
            } else {
                taken.append(oldest.prefix(room))
                chunks[head] = oldest.dropFirst(room)
            }
        }
        byteCount -= taken.count
        compact()
        return taken
    }

    mutating func removeAll() {
        chunks.removeAll(keepingCapacity: true)
        head = 0
        byteCount = 0
    }

    private mutating func compact() {
        if head == chunks.count {
            removeAll()
        } else if head > 64 && head > chunks.count / 2 {
            chunks.removeFirst(head)
            head = 0
        }
    }
}

/// The view that shows a terminal, as the controller sees it.
@MainActor
protocol HtermTerminalDisplay: AnyObject {
    func refreshPageFocus()
    func requestKeyboardFocus()
    func setApplicationCursor(_ enabled: Bool)
    func applyPageScrollHeight(_ height: CGFloat)
    func applyPageScrollTop(_ top: CGFloat)
    func pageSelectionChanged(_ rect: CGRect?)
    func pageLoadStateChanged(_ loaded: Bool)
    func deliverInput(_ text: String)
    func deliverResize(columns: Int, rows: Int)
    func deliverLoadState(_ loaded: Bool)
}

/// A link clicked in a terminal. Where it leads was chosen by whatever wrote it there, which can be
/// a program on another computer, and the text it shows need not say so.
@MainActor
enum TerminalLink {
    /// These show a page or begin a message. Any other kind can open a file or act in another app.
    private static let openAtOnce: Set<String> = ["http", "https", "mailto"]

    /// What a test's clicks came to; nothing leaves the app then.
    private(set) static var openedForTesting: [String] = []

    private static var isTesting: Bool {
#if DEBUG && os(macOS)
        if MacSelfTest.isRunning { return true }
#endif
        return WorkspaceTestHooks.isEnabled
    }

    static func open(_ text: String, from view: PlatformView) {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return }
        if openAtOnce.contains(scheme) {
            go(to: url)
            return
        }
        var address = url.absoluteString
        if address.count > 400 {
            address = "\(address.prefix(300)) … \(address.suffix(80))"
        }
        PlatformApp.ask("Open in Another App?", "A link in the terminal leads to\n\(address)", button: "Open", over: view) {
            go(to: url)
        }
    }

    private static func go(to url: URL) {
        guard !isTesting else {
            openedForTesting.append(url.absoluteString)
            return
        }
        PlatformApp.open(url)
    }
}

/// One terminal page in one web view, for as long as the controller lives.
///
/// Not main-actor isolated, because sessions call it from their output queues. Everything
/// that isn't marked otherwise belongs to the main thread.
final class HtermTerminalController: NSObject {
    struct OutputMetrics {
        let pendingBytes: Int
        let isLoaded: Bool
        let hostSizeReady: Bool
        let trimCount: Int
        let reloadCount: Int
        let discardCount: Int
    }

    /// Raised by the App Diagnostics button. It's the one memory signal a tester can trigger
    /// in the simulator.
    static let releaseScrollbackRequest = Notification.Name("com.pscal.terminal.releaseScrollbackRequest")

    static let debugEnabled: Bool = {
        let environment = ProcessInfo.processInfo.environment
        let value = environment["PSCALI_HERM_DEBUG"] ?? environment["PSCALI_PTY_OUTPUT_LOG"]
        return value.map { $0 != "0" } ?? false
    }()

    fileprivate static let pageMessageNames = [
        "load", "syncFocus", "focus", "sendInput", "resize", "propUpdate",
        "newScrollHeight", "newScrollTop", "openLink", "selectionChanged", "log",
    ]

    private static let maxBacklogBytes = 2 * 1024 * 1024
    private static let maxChunkBytes = 128 * 1024
    private static let reloadDelay: TimeInterval = 1.15
    /// How long layout has to stay quiet before a measurement counts.
    static let gridSettleDelay: TimeInterval = 0.12
    /// The same after the window itself changes size, which is most often a rotation: long
    /// enough to see its animation out.
    static let rotationSettleDelay: TimeInterval = 0.5
    private static var lastInstanceId = 0

    let instanceId: Int
    let webView: WKWebView
    var onLoaded: (() -> Void)?
    /// What was on the page is gone, and another is about to load. Said here because a page that no view
    /// shows can be lost as well: the system ends the pages of an app in the background to get memory.
    var onPageLost: (() -> Void)?

    var isLoaded: Bool { readShared().isLoaded }

    /// Whether a view has ever given this terminal a measured grid. Until then a session's
    /// estimate from SwiftUI's geometry is the best there is, and afterwards it's only noise.
    var hasMeasuredGrid: Bool { readShared().gridMeasured }

    /// Whether the runtime already has this size, so that telling it again would be a resize
    /// that changes nothing.
    func runtimeHasSize(columns: Int, rows: Int) -> Bool {
        readShared().runtimeGrid == TerminalGrid(columns: columns, rows: rows)
    }

    /// Whether the session's terminal holds this size now. Anything can have set it since this
    /// view last did: a program, `stty`, a window that has gone, so this, and not what was last
    /// sent, says whether a size still has to go.
    static func terminalHasSize(sessionId: UInt64, columns: Int, rows: Int) -> Bool {
        guard let grid = terminalGrid(ofSession: sessionId) else { return false }
        return grid == TerminalGrid(columns: columns, rows: rows)
    }

    private static func terminalGrid(ofSession sessionId: UInt64) -> TerminalGrid? {
        guard sessionId != 0 else { return nil }
        var columns: Int32 = 0
        var rows: Int32 = 0
        guard PSCALRuntimeGetSessionWinsize(sessionId, &columns, &rows) == 0, columns > 0, rows > 0 else {
            return nil
        }
        return TerminalGrid(columns: Int(columns), rows: Int(rows))
    }

    /// The few facts other threads ask about. Metrics and an attaching runtime read them from
    /// their own queues, and those queues can have the main thread waiting on them, so
    /// reading must never wait for the main thread in turn.
    private struct SharedState {
        var pendingBytes = 0
        var isLoaded = false
        /// The page's grid has been measured since it loaded, so output can land on it.
        var hostSizeReady = false
        var gridMeasured = false
        var runtimeGrid: TerminalGrid?
        var trimCount = 0
        var reloadCount = 0
        var discardCount = 0
    }

    private let sharedLock = NSLock()
    private var shared = SharedState()

    private let terminalWebView: TerminalWebView
    private let userContent: WKUserContentController
    private var memorySource: DispatchSourceMemoryPressure?

    /// The container showing this terminal right now. Scroll, selection, focus and cursor key
    /// messages go here and nowhere else.
    private weak var displayTarget: (any HtermTerminalDisplay)?
    /// The container holding the SwiftUI callbacks. Those closures capture the session, which
    /// owns this controller, so holding them here would keep the two alive for ever.
    private weak var callbackHost: (any HtermTerminalDisplay)?

    private var backlog = OutputBacklog()
    /// So many bytes at the head of it are output that a page before this one has had.
    private var backlogShownBefore = 0
    private var epoch = 1
    private var writeInFlight: Int?
    private var lastWriteId = 0
    private var outputHeldLogged = false
    private var trimLogged = false
    private var firstOutputLogged = false
    private var firstChunkLogged = false

    /// The view size the grid comes from. Tests read it.
    private(set) var lastHostSize: CGSize?
    private var measuredGrid: TerminalGrid?
    private var gridAwaitingSession: TerminalGrid?
    private var resizeSessionId: UInt64 = 0
    private var lastBoundSessionId: UInt64 = 0
    private var lastGridQuery = 0
    private var measureWork: DispatchWorkItem?
    private var measureDeadline: DispatchTime?

    private var styleScript: String?
    private var wantsPageFocus = false
    private var scrollToBottomQueued = false
    private var reloadQueued = false

    /// Returns a new controller from any thread. A caller off the main thread waits for it.
    static func makeOnMainThread() -> HtermTerminalController {
        if Thread.isMainThread {
            return HtermTerminalController()
        }
        return DispatchQueue.main.sync { HtermTerminalController() }
    }

    private override init() {
        Self.lastInstanceId += 1
        instanceId = Self.lastInstanceId

        let relay = PageMessageRelay()
        let content = WKUserContentController()
        let debugValue = Self.debugEnabled ? "true" : "false"
        let globals = "window.PSCALI_HERM_DEBUG = \(debugValue); window.PSCALI_HERM_INSTANCE_ID = \(instanceId);"
        content.addUserScript(WKUserScript(source: globals, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        Self.pageMessageNames.forEach { content.add(relay, name: $0) }
        userContent = content

        let configuration = WKWebViewConfiguration()
        configuration.userContentController = content
        configuration.setURLSchemeHandler(TerminalAssetSchemeHandler.shared, forURLScheme: TerminalAssetSchemeHandler.scheme)
        // The grid is enormous until a container sizes this, and that's expected: output
        // stays held until then.
        let web = TerminalWebView(frame: CGRect(x: 0, y: 0, width: 10_000, height: 10_000), configuration: configuration)
        terminalWebView = web
        webView = web

        super.init()

        relay.controller = self
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(sizeRefreshRequested(_:)),
                                               name: .terminalSizeRefreshRequested,
                                               object: nil)
        applyWebViewSettings()
        web.navigationDelegate = self
        startMemorySignals()
        tabInitLog("Hterm[\(instanceId)] created")
        loadPage()
    }

    deinit {
        memorySource?.cancel()
        measureWork?.cancel()
        NotificationCenter.default.removeObserver(self)
        let content = userContent
        let web = webView
        // The last reference can be dropped on a session's queue, and neither of these may be
        // touched there. Capturing the web view also makes sure it's released on main.
        let unregister = {
            Self.pageMessageNames.forEach { content.removeScriptMessageHandler(forName: $0) }
            withExtendedLifetime(web) {}
        }
        if Thread.isMainThread {
            unregister()
        } else {
            DispatchQueue.main.async(execute: unregister)
        }
    }

    func attach(to view: PlatformView) {
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // MARK: Shared state

    private func readShared() -> SharedState {
        sharedLock.lock()
        defer { sharedLock.unlock() }
        return shared
    }

    private func updateShared(_ change: (inout SharedState) -> Void) {
        sharedLock.lock()
        defer { sharedLock.unlock() }
        change(&shared)
    }

    func outputMetrics() -> OutputMetrics {
        let state = readShared()
        return OutputMetrics(pendingBytes: state.pendingBytes,
                             isLoaded: state.isLoaded,
                             hostSizeReady: state.hostSizeReady,
                             trimCount: state.trimCount,
                             reloadCount: state.reloadCount,
                             discardCount: state.discardCount)
    }

    // MARK: Output

    /// Output, snapshots and discards all reach the main thread this way, and sessions depend
    /// on them staying in order. A detach schedules its discard on main and the next attach
    /// sends a snapshot straight after: if the snapshot jumped that queue the discard would
    /// wipe it, and output that followed the snapshot would be overwritten by it.
    private func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    func enqueueOutput(_ data: Data) {
        guard !data.isEmpty else { return }
        onMain { [weak self] in
            self?.addToBacklog(data)
        }
    }

    /// `replacingScrollback` when what the page has above its screen is to go as well. The first `shownBefore`
    /// bytes are what programs printed on a page before this one: what they asked there has been answered.
    func reloadFromSnapshot(_ data: Data, replacingScrollback: Bool = false, shownBefore: Int = 0) {
        onMain { [weak self] in
            guard let self else { return }
            self.epoch += 1
            self.backlog.removeAll()
            self.backlog.append(data)
            self.backlogShownBefore = shownBefore
            let pending = self.backlog.byteCount
            self.updateShared {
                $0.pendingBytes = pending
                $0.reloadCount += 1
            }
            // A page that isn't up yet gets this epoch when it says it has loaded.
            if self.isLoaded {
                if replacingScrollback {
                    self.callPage("exports.clearScrollback()")
                }
                self.callPage("exports.resetForEpoch(\(self.epoch))")
                self.scheduleGridMeasure()
            }
            self.deliverOutput()
        }
    }

    func discardPendingOutput() {
        onMain { [weak self] in
            guard let self else { return }
            self.epoch += 1
            self.backlog.removeAll()
            self.backlogShownBefore = 0
            self.updateShared {
                $0.pendingBytes = 0
                $0.discardCount += 1
            }
        }
    }

    private func addToBacklog(_ data: Data) {
        if Self.debugEnabled && !firstOutputLogged {
            firstOutputLogged = true
            NSLog("%@", "Hterm[\(instanceId)] first output queued, \(data.count) bytes")
        }
        backlog.append(data)
        let before = backlog.byteCount
        let trimmed = backlog.trim(toAtMost: Self.maxBacklogBytes)
        let pending = backlog.byteCount
        backlogShownBefore = max(0, backlogShownBefore - (before - pending))
        updateShared {
            $0.pendingBytes = pending
            if trimmed {
                $0.trimCount += 1
            }
        }
        if trimmed && !trimLogged {
            trimLogged = true
            logAlways("output backlog passed \(Self.maxBacklogBytes) bytes, dropping the oldest")
        }
        deliverOutput()
    }

    /// Sends the next chunk unless one is on its way. The page answering is the flow control:
    /// each answer sends the next chunk, always of the current epoch, so nothing queued before
    /// an epoch change goes out after it.
    private func deliverOutput() {
        guard writeInFlight == nil, !backlog.isEmpty else { return }
        let state = readShared()
        guard state.isLoaded, state.hostSizeReady else {
            if !outputHeldLogged {
                outputHeldLogged = true
                tabInitLog("Hterm[\(instanceId)] holding output bytes=\(backlog.byteCount) loaded=\(state.isLoaded) hostReady=\(state.hostSizeReady)")
            }
            return
        }
        if outputHeldLogged {
            outputHeldLogged = false
            tabInitLog("Hterm[\(instanceId)] releasing held output bytes=\(backlog.byteCount)")
        }

        let again = backlogShownBefore > 0
        let chunk = backlog.take(upTo: again ? min(backlogShownBefore, Self.maxChunkBytes) : Self.maxChunkBytes)
        if again { backlogShownBefore -= chunk.count }
        let pending = backlog.byteCount
        updateShared { $0.pendingBytes = pending }
        if Self.debugEnabled && !firstChunkLogged {
            firstChunkLogged = true
            NSLog("%@", "Hterm[\(instanceId)] first chunk sent, \(chunk.count) bytes")
        }

        lastWriteId += 1
        let writeId = lastWriteId
        writeInFlight = writeId
        let script = "exports.writeB64ForEpoch(\(epoch), \"\(chunk.base64EncodedString())\", \(again))"
        webView.evaluateJavaScript(script) { [weak self] _, error in
            guard let self else { return }
            if let error {
                self.logAlways("write failed: \(error.localizedDescription)")
            }
            // A different id means the page was restarted while this was out.
            guard self.writeInFlight == writeId else { return }
            self.writeInFlight = nil
            self.deliverOutput()
        }
    }

    // MARK: Page load and recovery

    private func loadPage() {
        guard let url = URL(string: "\(TerminalAssetSchemeHandler.scheme)://terminal/term.html") else {
            logAlways("no URL for the terminal page")
            return
        }
        tabInitLog("Hterm[\(instanceId)] loading page")
        if Self.debugEnabled {
            NSLog("%@", "Hterm[\(instanceId)] loading \(url.absoluteString)")
        }
        webView.load(URLRequest(url: url))
    }

    @MainActor
    private func pageDidLoad() {
        tabInitLog("Hterm[\(instanceId)] page reports load")
        if Self.debugEnabled {
            NSLog("%@", "Hterm[\(instanceId)] load message")
        }
        let wasLoaded = isLoaded
        // A new page has no grid yet, whatever the last one had. Output waits for its own.
        measuredGrid = nil
        updateShared {
            $0.isLoaded = true
            $0.hostSizeReady = false
        }
        writeInFlight = nil

        // A page starts at epoch 1 and ours only goes up, and the page drops any write stamped
        // with another epoch, which would lose a whole tab's output without a word. Two things
        // separate them: a snapshot that arrived before the page was ready, and a page that
        // comes back after web content died. Both end here. This goes first because the
        // callbacks just below can send a snapshot, and resetting after that would wipe it.
        callPage("exports.resetForEpoch(\(epoch))")

        onLoaded?()
        if !wasLoaded {
            pageLoadStateDidChange(true)
        }

        // Style has to reach the page before output: programs ask for the terminal's colours,
        // and until now the page's colours are transparent placeholders.
        sendStyle()
        sendPageFocus()
        // Held output goes out when this answers, or when a view first has a size.
        measureGrid(reason: "load")
    }

    @MainActor
    private func pageLoadStateDidChange(_ loaded: Bool) {
        displayTarget?.pageLoadStateChanged(loaded)
        callbackHost?.deliverLoadState(loaded)
    }

    /// The page has gone. Queued output stays for the next page, and so do the style and focus.
    @MainActor
    fileprivate func recoverPage(reason: String) {
        logAlways("page lost (\(reason)), reloading")
        tabInitLog("Hterm[\(instanceId)] page lost: \(reason)")
        let wasLoaded = isLoaded
        updateShared {
            $0.isLoaded = false
            $0.hostSizeReady = false
        }
        measuredGrid = nil
        cancelGridMeasure()
        // WebKit may never answer a write sent to a dead process.
        writeInFlight = nil
        onPageLost?()
        if wasLoaded {
            pageLoadStateDidChange(false)
        }
        guard !reloadQueued else { return }
        reloadQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.reloadDelay) { [weak self] in
            guard let self else { return }
            self.reloadQueued = false
            tabInitLog("Hterm[\(self.instanceId)] reloading page")
            self.loadPage()
        }
    }

    // MARK: Messages from the page

    @MainActor
    fileprivate func handlePageMessage(name: String, body: Any) {
        switch name {
        case "load":
            pageDidLoad()
        case "syncFocus":
            displayTarget?.refreshPageFocus()
        case "focus":
            displayTarget?.requestKeyboardFocus()
        case "sendInput":
            if let text = body as? String {
                callbackHost?.deliverInput(text)
            }
        case "resize":
            pageReportedGrid(body)
        case "propUpdate":
            if let pair = body as? [Any], pair.count == 2,
               pair[0] as? String == "applicationCursor", let enabled = pair[1] as? Bool {
                displayTarget?.setApplicationCursor(enabled)
            }
        case "newScrollHeight":
            if let height = (body as? NSNumber)?.doubleValue {
                displayTarget?.applyPageScrollHeight(CGFloat(height))
            }
        case "newScrollTop":
            if let top = (body as? NSNumber)?.doubleValue {
                displayTarget?.applyPageScrollTop(CGFloat(top))
            }
        case "openLink":
            if let text = body as? String {
                TerminalLink.open(text, from: webView)
            }
        case "selectionChanged":
            displayTarget?.pageSelectionChanged(Self.selectionRect(from: body))
        case "log":
            if let text = body as? String {
                logAlways(text)
            }
        default:
            break
        }
    }

    private static func selectionRect(from body: Any) -> CGRect? {
        guard let object = body as? [String: Any],
              let x = object["x"] as? NSNumber,
              let y = object["y"] as? NSNumber,
              let width = object["width"] as? NSNumber,
              let height = object["height"] as? NSNumber else {
            return nil
        }
        return CGRect(x: x.doubleValue, y: y.doubleValue, width: width.doubleValue, height: height.doubleValue)
    }

    // MARK: Grid

    // The grid has one source: the size of the view, measured. The page works it out from that
    // size and its cell size, and nothing else has a say. Layout comes in bursts and can pass
    // through sizes that never last, so the page follows the view at once and the runtime only
    // hears when things have gone quiet. Anything that disagrees with the measurement (what
    // hterm reports, what a session told the runtime) can do no more than ask for a new one.
    // A measurement never starts another, which is what stops all this feeding itself.

    /// A view's size. The container reports only a view that is really showing and has a size:
    /// one that's hidden, detached or empty isn't a resize, and the terminal keeps what it has.
    func noteHostSize(_ size: CGSize) {
        guard size != lastHostSize else { return }
        lastHostSize = size
        tabInitLog("Hterm[\(instanceId)] host size \(size.width)x\(size.height)")
        if Self.debugEnabled {
            NSLog("%@", "Hterm[\(instanceId)] host size \(size.width)x\(size.height)")
        }
        // A page still loading measures when it says it has loaded.
        guard isLoaded else { return }
        // Any answer still on its way is now out of date.
        lastGridQuery += 1
        webView.evaluateJavaScript(Self.measureScript(for: size), completionHandler: nil)
        scheduleGridMeasure()
    }

    private static func measureScript(for size: CGSize) -> String {
        "exports.measureGrid(\(Double(size.width)), \(Double(size.height)))"
    }

    /// Measures once layout has stayed quiet this long. Asking again pushes it back, never
    /// forward, and nothing is left running once it has fired.
    func scheduleGridMeasure(after delay: TimeInterval = HtermTerminalController.gridSettleDelay) {
        guard isLoaded, lastHostSize != nil else { return }
        let requested = DispatchTime.now() + delay
        let deadline = max(measureDeadline ?? requested, requested)
        measureDeadline = deadline
        measureWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.measureWork = nil
            self.measureDeadline = nil
            if self.isLoaded {
                self.measureGrid(reason: "settled")
            }
        }
        measureWork = work
        DispatchQueue.main.asyncAfter(deadline: deadline, execute: work)
    }

    private func cancelGridMeasure() {
        measureWork?.cancel()
        measureWork = nil
        measureDeadline = nil
    }

    /// Asks the page for the grid that fits the view now. Without a usable size so far there's
    /// nothing to ask: the page is still at its enormous starting size.
    private func measureGrid(reason: String) {
        guard let size = lastHostSize else { return }
        lastGridQuery += 1
        let query = lastGridQuery
        sshResizeLog("[ssh-resize] hterm[\(instanceId)] measure (\(reason)) \(size.width)x\(size.height)")
        webView.evaluateJavaScript(Self.measureScript(for: size)) { [weak self] result, error in
            guard let self, query == self.lastGridQuery else { return }
            if let error {
                self.logAlways("measuring the grid failed: \(error.localizedDescription)")
                // Better output on a doubtful grid than none at all.
                self.updateShared { $0.hostSizeReady = true }
                self.deliverOutput()
                return
            }
            // A view too small for one cell answers with nothing, and the next size decides.
            guard result is [Any], let grid = TerminalGrid(pageValue: result) else { return }
            self.adoptMeasuredGrid(grid)
        }
    }

    @MainActor
    private func adoptMeasuredGrid(_ grid: TerminalGrid) {
        sshResizeLog("[ssh-resize] hterm[\(instanceId)] measured \(grid.columns)x\(grid.rows)")
        measuredGrid = grid
        updateShared {
            $0.hostSizeReady = true
            $0.gridMeasured = true
        }
        forwardToRuntime(grid)
        callbackHost?.deliverResize(columns: grid.columns, rows: grid.rows)
        deliverOutput()
    }

    /// hterm reports whatever it has just worked out, or was just told, and on its own that
    /// goes nowhere. If it isn't what was measured, then the next measurement settles it.
    @MainActor
    private func pageReportedGrid(_ body: Any) {
        if TerminalGrid(pageValue: body) != measuredGrid {
            scheduleGridMeasure()
        }
    }

    private func forwardToRuntime(_ grid: TerminalGrid) {
        guard resizeSessionId != 0 else {
            sshResizeLog("[ssh-resize] hterm[\(instanceId)] deferring \(grid.columns)x\(grid.rows), no session")
            gridAwaitingSession = grid
            return
        }
        // Re-attaching a view or switching tabs measures again, and that's not a resize. What
        // the terminal holds decides, not what this view last sent: something else may have
        // changed it since, and then the view's grid has to go again.
        if Self.terminalGrid(ofSession: resizeSessionId) == grid {
            updateShared { $0.runtimeGrid = grid }
            return
        }
        sshResizeLog("[ssh-resize] hterm[\(instanceId)] forwarding \(grid.columns)x\(grid.rows) to session \(resizeSessionId)")
        PSCALRuntimeUpdateSessionWindowSize(resizeSessionId, Int32(grid.columns), Int32(grid.rows))
        updateShared { $0.runtimeGrid = grid }
    }

    /// `reset`, or anything else that wants the true size back: measure, and send the result.
    @objc private func sizeRefreshRequested(_ note: Notification) {
        guard let sessionId = note.userInfo?["sessionId"] as? UInt64,
              sessionId != 0, sessionId == resizeSessionId else { return }
        sshResizeLog("[ssh-resize] hterm[\(instanceId)] size refresh requested")
        updateShared { $0.runtimeGrid = nil }
        if let grid = measuredGrid {
            forwardToRuntime(grid)
        }
        measureGrid(reason: "refresh")
    }

    func setResizeSessionId(_ sessionId: UInt64) {
        sshResizeLog("[ssh-resize] hterm[\(instanceId)] session \(sessionId)")
        resizeSessionId = sessionId
        guard sessionId != 0 else { return }
        // A different session starts knowing nothing of what the last one was told.
        if lastBoundSessionId != 0 && lastBoundSessionId != sessionId {
            updateShared { $0.runtimeGrid = nil }
        }
        lastBoundSessionId = sessionId
        if let waiting = gridAwaitingSession {
            gridAwaitingSession = nil
            // If the runtime has been told something else since, that's the newer word.
            let known = readShared().runtimeGrid
            if known == nil || known == waiting {
                forwardToRuntime(waiting)
            }
        }
        // A session that binds late still has to learn the true size.
        scheduleGridMeasure()
    }

    /// What a session has told the runtime for itself. If that's not what the view measured,
    /// the measurement has the last word.
    func noteRuntimeSize(columns: Int, rows: Int) {
        guard columns > 0, rows > 0 else { return }
        let grid = TerminalGrid(columns: columns, rows: rows)
        updateShared { $0.runtimeGrid = grid }
        if grid != measuredGrid {
            scheduleGridMeasure()
        }
    }

    /// Sessions pass on here what they've settled on. The page doesn't take orders on its grid
    /// any more, so a request that disagrees with the view only prompts a new measurement.
    func forceGridSize(columns: Int, rows: Int) {
        let request = TerminalGrid(columns: max(1, columns), rows: max(1, rows))
        guard request != measuredGrid else { return }
        sshResizeLog("[ssh-resize] hterm[\(instanceId)] grid request \(request.columns)x\(request.rows)")
        scheduleGridMeasure()
    }

    // MARK: Style and focus

    func applyStyle(font: PlatformFont, foreground: PlatformColor, background: PlatformColor) {
        var style: [String: Any] = [
            "foregroundColor": Self.cssColor(foreground, in: webView, fallback: "#FFFFFF"),
            "backgroundColor": Self.cssColor(background, in: webView, fallback: "#000000"),
            "fontFamily": font.pageFamilyName,
            "fontSize": Double(font.pointSize),
            "blinkCursor": false,
            "cursorShape": "BLOCK",
        ]
        if PlatformApp.pageDrawsBackground {
            style["pageBackgroundColor"] = style["backgroundColor"]
        }
        guard let json = try? JSONSerialization.data(withJSONObject: style, options: [.sortedKeys]),
              let text = String(data: json, encoding: .utf8) else {
            return
        }
        // SwiftUI updates far more often than the style changes, and each application has the
        // page re-measure and report three times, which can itself bring on another update.
        let script = "exports.updateStyle(\(text))"
        guard script != styleScript else { return }
        styleScript = script
        if isLoaded {
            sendStyle()
        }
    }

    private static func cssColor(_ color: PlatformColor, in view: PlatformView, fallback: String) -> String {
        guard let rgb = color.rgbComponents(in: view) else { return fallback }
        // Colours from an extended colour space can read outside 0...1.
        let byte = { (component: CGFloat) in UInt32(max(0, min(255, component * 255))) }
        return String(format: "#%02X%02X%02X", byte(rgb.red), byte(rgb.green), byte(rgb.blue))
    }

    private func sendStyle() {
        guard let styleScript else { return }
        webView.evaluateJavaScript(styleScript) { [weak self] _, error in
            guard let self else { return }
            if let error {
                self.logAlways("updateStyle failed: \(error.localizedDescription)")
            }
            // Early grid reports can be stale while the new font settles.
            self.scheduleGridMeasure()
        }
    }

    func setPageFocused(_ focused: Bool) {
        wantsPageFocus = focused
        if isLoaded {
            sendPageFocus()
        }
    }

    private func sendPageFocus() {
        callPage("exports.setFocused(\(wantsPageFocus))")
    }

    // MARK: Calls from the container

    func bindDisplay(_ container: any HtermTerminalDisplay) {
        displayTarget = container
    }

    func unbindDisplay(_ container: any HtermTerminalDisplay) {
        if displayTarget === container {
            displayTarget = nil
        }
    }

    func adoptCallbacks(from container: any HtermTerminalDisplay) {
        callbackHost = container
    }

    func setEditActions(copy: @escaping () -> Void, paste: @escaping (String) -> Void) {
        terminalWebView.copyAction = copy
        terminalWebView.pasteAction = paste
    }

    /// The page should treat this as user activity and stop showing history.
    func noteUserInput() {
        guard isLoaded else { return }
        callPage("exports.setUserGesture()")
        scheduleScrollToBottom()
    }

    /// Brings the newest lines back into view, as the keyboard shows or hides. No input is sent.
    func scheduleScrollToBottom() {
        guard isLoaded else { return }
        // Calls can arrive far faster than it's worth scrolling for.
        guard !scrollToBottomQueued else { return }
        scrollToBottomQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.scrollToBottomQueued = false
            if self.isLoaded {
                self.callPage("exports.scrollToBottom()")
            }
        }
    }

    func copySelection() {
        if isLoaded {
            callPage("exports.copy()")
        }
    }

#if os(macOS)
    enum PageCommand: String {
        case selectAll = "selectAll()"
        case pageUp = "scrollPages(-1)"
        case pageDown = "scrollPages(1)"
        case scrollToTop = "scrollToTop()"
        case scrollToBottom = "scrollToBottom()"
        case clearScrollback = "clearScrollback()"
        case find = "find()"
    }

    func perform(_ command: PageCommand) {
        if isLoaded {
            callPage("exports.\(command.rawValue)")
        }
    }

    /// The selected text, or nil if there is none.
    @MainActor
    func selectedText(_ done: @escaping @MainActor (String?) -> Void) {
        webView.evaluateJavaScript("exports.selectionText()") { value, _ in
            let text = value as? String ?? ""
            done(text.isEmpty ? nil : text)
        }
    }

    /// The cell the cursor is in, from the web view's top left.
    @MainActor
    func cursorCell(_ done: @escaping @MainActor (CGRect?) -> Void) {
        webView.evaluateJavaScript("exports.cursorRect()") { value, _ in
            let side = (value as? [NSNumber] ?? []).map { CGFloat($0.doubleValue) }
            done(side.count == 4 ? CGRect(x: side[0], y: side[1], width: side[2], height: side[3]) : nil)
        }
    }
#endif

    func movePageScrollTop(_ top: CGFloat) {
        guard top.isFinite else { return }
        // Goes out whatever the load state, and a page that isn't there just fails.
        webView.evaluateJavaScript("exports.newScrollTop(\(top))", completionHandler: nil)
    }

    // MARK: Memory pressure

    /// All three signals, because none covers the others: the dispatch source fires first on a
    /// device but follows the Mac's memory in the simulator, the notification is the documented
    /// warning, and only the diagnostics request can be raised on demand.
    private func startMemorySignals() {
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            guard let event = source?.data else { return }
            self?.releaseScrollback(critical: event.contains(.critical))
        }
        source.resume()
        memorySource = source

        let center = NotificationCenter.default
        if let warning = PlatformApp.memoryWarningNotification {
            center.addObserver(self, selector: #selector(memorySignalReceived), name: warning, object: nil)
        }
        center.addObserver(self, selector: #selector(memorySignalReceived),
                           name: Self.releaseScrollbackRequest, object: nil)
    }

    @objc private func memorySignalReceived() {
        onMain { [weak self] in
            self?.releaseScrollback(critical: false)
        }
    }

    private func releaseScrollback(critical: Bool) {
        runtimeDebugLog("[Hterm \(instanceId)] memory pressure signalled (critical=\(critical))")
        guard isLoaded else {
            runtimeDebugLog("[Hterm \(instanceId)] page not loaded, nothing to release")
            return
        }
        let severity = critical ? "critical" : "warning"
        webView.evaluateJavaScript("exports.releaseMemory(\(critical ? 200 : 1000))") { [weak self] result, error in
            guard let self else { return }
            if let error {
                self.logAlways("releaseMemory failed: \(error.localizedDescription)")
                return
            }
            let counts = result as? [NSNumber] ?? []
            let before = counts.first?.intValue ?? -1
            let after = counts.count > 1 ? counts[1].intValue : -1
            let line = "[Hterm \(self.instanceId)] \(severity) memory pressure, scrollback \(before) -> \(after) rows"
            runtimeDebugLog(line)
            NSLog("%@", line)
        }
    }

    // MARK: Helpers

    /// Calls a page function that has nothing to return.
    private func callPage(_ script: String) {
        webView.evaluateJavaScript(script) { [weak self] _, error in
            if let error {
                self?.logAlways("\(script) failed: \(error.localizedDescription)")
            }
        }
    }

    private func logAlways(_ message: String) {
        NSLog("%@", "[Hterm \(instanceId)] \(message)")
    }
}

extension HtermTerminalController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navigationFailed(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        recoverPage(reason: "web content process terminated")
    }

    @MainActor
    private func navigationFailed(_ error: Error) {
        let failure = error as NSError
        if failure.domain == NSURLErrorDomain && failure.code == NSURLErrorCancelled {
            return
        }
        // The termination callback already deals with this one.
        if failure.domain == WKErrorDomain && failure.code == WKError.Code.webContentProcessTerminated.rawValue {
            return
        }
        recoverPage(reason: failure.localizedDescription)
    }
}

/// WebKit keeps its message handlers alive, so the controller can't be one and ever be freed.
private final class PageMessageRelay: NSObject {
    weak var controller: HtermTerminalController?
}

extension PageMessageRelay: WKScriptMessageHandler {
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        controller?.handlePageMessage(name: message.name, body: message.body)
    }
}

/// Serves the page's files out of the app bundle.
private final class TerminalAssetSchemeHandler: NSObject {
    static let shared = TerminalAssetSchemeHandler()
    static let scheme = "pscal-terminal"

    private static let mimeTypes = [
        "term.html": "text/html",
        "term.css": "text/css",
        "term.js": "application/javascript",
        "hterm_all.js": "application/javascript",
    ]

    private let cacheLock = NSLock()
    private var cache: [String: Data] = [:]

    private func contents(of name: String) -> Data? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached = cache[name] {
            return cached
        }
        guard let url = Bundle.main.url(forResource: name, withExtension: nil, subdirectory: "TerminalWeb"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        cache[name] = data
        return data
    }

    fileprivate func serve(_ task: WKURLSchemeTask) {
        guard let url = task.request.url else {
            task.didFailWithError(NSError(domain: NSURLErrorDomain, code: NSURLErrorBadURL))
            return
        }
        let last = url.lastPathComponent
        let name = (last.isEmpty || last == "/") ? "term.html" : last
        guard let mimeType = Self.mimeTypes[name], let data = contents(of: name) else {
            task.didFailWithError(NSError(domain: NSURLErrorDomain,
                                          code: NSURLErrorFileDoesNotExist,
                                          userInfo: [NSLocalizedDescriptionKey: "No terminal resource named \(name)"]))
            return
        }
        task.didReceive(URLResponse(url: url, mimeType: mimeType, expectedContentLength: data.count, textEncodingName: "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }
}

extension TerminalAssetSchemeHandler: WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        serve(urlSchemeTask)
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}
