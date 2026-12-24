// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The gestures and keys Workspace listens for, made of the mouse, the trackpad and the
// keyboard. See MacUIKitViews.

import AppKit
import ObjectiveC

// MARK: - Gestures

final class UITouch {
    let view: NSView?
    init(view: NSView?) { self.view = view }
}

@MainActor
protocol UIGestureRecognizerDelegate: AnyObject {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool
}

extension UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { true }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }
}

@MainActor
class UIGestureRecognizer: NSObject {
    enum State {
        case possible, began, changed, ended, cancelled, failed
        static let recognized = State.ended
    }

    private weak var target: AnyObject?
    private let action: Selector
    fileprivate(set) weak var view: NSView?
    fileprivate(set) var state = State.possible
    weak var delegate: UIGestureRecognizerDelegate?
    var isEnabled = true
    var cancelsTouchesInView = true
    var numberOfTouchesRequired = 1

    /// In the window.
    fileprivate var point = CGPoint.zero

    init(target: AnyObject, action: Selector) {
        self.target = target
        self.action = action
    }

    func location(in other: NSView?) -> CGPoint {
        other?.convert(point, from: nil) ?? point
    }

    fileprivate func fire(_ state: State, at point: CGPoint) {
        self.point = point
        self.state = state
        if let target { NSApp.sendAction(action, to: target, from: self) }
    }

    fileprivate func wants(_ touch: UITouch) -> Bool {
        isEnabled && delegate?.gestureRecognizer(self, shouldReceive: touch) != false
    }
}

final class UITapGestureRecognizer: UIGestureRecognizer {
    var numberOfTapsRequired = 1
    /// As the button goes down, where a Mac brings a window forward.
    var firesOnPress = false
    /// Each click says which of a double click it is, so a single one needn't wait.
    func require(toFail other: UIGestureRecognizer) {}
}

final class UILongPressGestureRecognizer: UIGestureRecognizer {
    var minimumPressDuration: TimeInterval = 0.5
}

final class UIPanGestureRecognizer: UIGestureRecognizer {
    private var origin = CGPoint.zero

    fileprivate func start(at point: CGPoint) {
        origin = point
        self.point = point
    }

    func translation(in other: NSView?) -> CGPoint {
        let now = location(in: other)
        let then = other?.convert(origin, from: nil) ?? origin
        return CGPoint(x: now.x - then.x, y: now.y - then.y)
    }

    func setTranslation(_ translation: CGPoint, in other: NSView?) {
        let now = location(in: other)
        let then = CGPoint(x: now.x - translation.x, y: now.y - translation.y)
        origin = other?.convert(then, to: nil) ?? then
    }
}

final class UISwipeGestureRecognizer: UIGestureRecognizer {
    enum Direction { case left, right }
    var direction = Direction.right
}

private var recognizersKey: UInt8 = 0

extension NSView {
    fileprivate var uiRecognizers: [UIGestureRecognizer] {
        get { objc_getAssociatedObject(self, &recognizersKey) as? [UIGestureRecognizer] ?? [] }
        set { objc_setAssociatedObject(self, &recognizersKey, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
    }

    func addGestureRecognizer(_ recognizer: UIGestureRecognizer) {
        recognizer.view = self
        uiRecognizers.append(recognizer)
        MacUIKitEvents.start()
    }
}

/// Sees the app's events before its views do. A control still gets its own click, unless a
/// gesture has taken it over.
@MainActor
enum MacUIKitEvents {
    private static var monitor: Any?
    /// What the keys go to first. Workspace, while it's on screen.
    static weak var keyRouter: TerminalKeyRouting?

    static func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .scrollWheel, .swipe, .keyDown,
        ]) { event in
            MainActor.assumeIsolated { handle(event) ? nil : event }
        }
    }

    /// Whether that's the end of the event.
    private static func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown: pressed(event)
        case .leftMouseDragged: dragged(event)
        case .leftMouseUp: released(event)
        case .rightMouseDown: return rightPressed(event)
        case .scrollWheel: scrolled(event)
        case .swipe: swiped(event.deltaX > 0 ? .left : .right, event, anywhere: true)
        case .keyDown: return keyPressed(event)
        default: break
        }
        return false
    }

    // MARK: The mouse

    private static var pressedView: NSView?
    private static var pressedAt = CGPoint.zero
    private static var candidates: [UIGestureRecognizer] = []
    private static var active: UIGestureRecognizer?
    private static var pressTimer: Timer?

    /// From the view under the event outwards.
    private static func chain(_ event: NSEvent) -> [NSView] {
        guard let content = event.window?.contentView, event.window?.attachedSheet == nil else { return [] }
        let point = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        return Array(sequence(first: content.hitTest(point), next: { $0?.superview }).compactMap { $0 })
    }

    private static func pressed(_ event: NSEvent) {
        reset()
        let views = chain(event)
        guard let hit = views.first else { return }
        pressedView = hit
        pressedAt = event.locationInWindow
        let touch = UITouch(view: hit)
        candidates = views.flatMap(\.uiRecognizers).filter { $0.numberOfTouchesRequired == 1 && $0.wants(touch) }
        candidates.forEach { $0.state = .possible }
        for case let tap as UITapGestureRecognizer in candidates where tap.firesOnPress {
            tap.fire(.ended, at: pressedAt)
        }
        candidates.removeAll { ($0 as? UITapGestureRecognizer)?.firesOnPress == true }
        for case let pan as UIPanGestureRecognizer in candidates { pan.start(at: pressedAt) }
        if let press = candidates.lazy.compactMap({ $0 as? UILongPressGestureRecognizer }).first {
            let timer = Timer(timeInterval: press.minimumPressDuration, repeats: false) { _ in
                MainActor.assumeIsolated { begin(press, at: pressedAt) }
            }
            RunLoop.main.add(timer, forMode: .common)
            pressTimer = timer
        }
    }

    private static func begin(_ recognizer: UIGestureRecognizer, at point: CGPoint) {
        pressTimer?.invalidate()
        pressTimer = nil
        candidates = []
        active = recognizer
        if recognizer.cancelsTouchesInView {
            sequence(first: pressedView, next: { $0?.superview }).compactMap { $0 as? UIControl }.first?.cancelTracking()
        }
        recognizer.fire(.began, at: point)
    }

    private static func dragged(_ event: NSEvent) {
        let point = event.locationInWindow
        if let active {
            active.fire(.changed, at: point)
            return
        }
        guard hypot(point.x - pressedAt.x, point.y - pressedAt.y) > 3 else { return }
        pressTimer?.invalidate()
        pressTimer = nil
        if let pan = candidates.lazy.compactMap({ $0 as? UIPanGestureRecognizer }).first {
            begin(pan, at: point)
        } else {
            candidates = []
        }
    }

    private static func released(_ event: NSEvent) {
        let point = event.locationInWindow
        let taps = candidates.compactMap { $0 as? UITapGestureRecognizer }.filter { $0.numberOfTapsRequired == event.clickCount
            || ($0.numberOfTapsRequired == 1 && event.clickCount > 1) }
        let held = active
        reset()
        if let held {
            held.fire(.ended, at: point)
        } else if let first = taps.first {
            first.fire(.ended, at: point)
            for other in taps.dropFirst() where other.delegate?.gestureRecognizer(other, shouldRecognizeSimultaneouslyWith: first) == true {
                other.fire(.ended, at: point)
            }
        }
    }

    private static func reset() {
        pressTimer?.invalidate()
        pressTimer = nil
        candidates = []
        active = nil
        pressedView = nil
    }

    /// A Mac's way to ask for what a long press does. A view's own menu goes first.
    private static func rightPressed(_ event: NSEvent) -> Bool {
        reset()
        let views = chain(event)
        guard let hit = views.first else { return false }
        let touch = UITouch(view: hit)
        for view in views {
            if view.menu(for: event) != nil { return false }
            // A web page or a terminal, which asks for its menu in its own time.
            guard view is UIView else { return false }
            if let press = view.uiRecognizers.lazy.compactMap({ $0 as? UILongPressGestureRecognizer }).first(where: { $0.wants(touch) }) {
                press.fire(.began, at: event.locationInWindow)
                press.fire(.ended, at: event.locationInWindow)
                return true
            }
        }
        return false
    }

    // MARK: Swipes

    private static var swept: CGFloat = 0
    private static var hasSwiped = false

    private static func scrolled(_ event: NSEvent) {
        if event.phase == .began {
            swept = 0
            hasSwiped = false
        }
        guard event.phase == .changed, !hasSwiped, abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return }
        swept += event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        if abs(swept) > 80 {
            hasSwiped = true
            swiped(swept < 0 ? .left : .right, event, anywhere: false)
        }
    }

    /// Two fingers sideways on a page or a list scroll it, so `anywhere` is for three.
    private static func swiped(_ direction: UISwipeGestureRecognizer.Direction, _ event: NSEvent, anywhere: Bool) {
        let views = chain(event)
        let touch = UITouch(view: views.first)
        for view in views {
            if let swipe = view.uiRecognizers.lazy.compactMap({ $0 as? UISwipeGestureRecognizer })
                .first(where: { $0.direction == direction && $0.wants(touch) }) {
                swipe.fire(.ended, at: event.locationInWindow)
                return
            }
            guard anywhere || (view is UIView && !(view is UIScrollView)) else { return }
        }
    }

    // MARK: Keys

    private static func keyPressed(_ event: NSEvent) -> Bool {
        send(UIKey(keyCode: UIKeyboardHIDUsage(macKeyCode: event.keyCode), modifierFlags: event.modifierFlags,
                   charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? ""), in: event.window)
    }

    /// What Command and `input` do in Workspace, for the menu bar. False if it isn't on screen.
    static func sendCommand(_ input: String, shift: Bool = false) -> Bool {
        send(UIKey(keyCode: .other, modifierFlags: shift ? [.command, .shift] : .command, charactersIgnoringModifiers: input),
             in: NSApp.keyWindow ?? NSApp.mainWindow ?? TerminalRootViewController.shared.mainWindow)
    }

    private static func send(_ key: UIKey, in window: NSWindow?) -> Bool {
        guard let router = keyRouter, let controller = router as? UIViewController, let window,
              window.attachedSheet == nil, controller.viewIfLoaded?.window === window else { return false }
        if router.handleWindowPresses(UIPressesEvent(allPresses: [UIPress(key: key)])) { return true }
        var responder = window.firstResponder
        while let current = responder {
            let commands = (current as? UIView)?.keyCommands ?? (current as? UIViewController)?.keyCommands ?? []
            if let command = commands.first(where: { $0.matches(key) }) {
                return NSApp.sendAction(command.action, to: current, from: command)
            }
            responder = current.nextResponder
        }
        return false
    }
}

// MARK: - Keys

typealias UIKeyModifierFlags = NSEvent.ModifierFlags

extension NSEvent.ModifierFlags {
    static let alternate = NSEvent.ModifierFlags.option
    fileprivate static let shortcut: NSEvent.ModifierFlags = [.command, .shift, .option, .control]
}

/// The keys Workspace asks after by their place, not what they type.
enum UIKeyboardHIDUsage {
    case keyboardTab, keyboardLeftArrow, keyboardRightArrow, keyboardUpArrow, keyboardDownArrow, other

    init(macKeyCode: UInt16) {
        switch macKeyCode {
        case 48: self = .keyboardTab
        case 123: self = .keyboardLeftArrow
        case 124: self = .keyboardRightArrow
        case 125: self = .keyboardDownArrow
        case 126: self = .keyboardUpArrow
        default: self = .other
        }
    }
}

struct UIKey {
    let keyCode: UIKeyboardHIDUsage
    let modifierFlags: UIKeyModifierFlags
    let charactersIgnoringModifiers: String
}

struct UIPress {
    enum Phase { case began }
    let phase = Phase.began
    let key: UIKey?
}

struct UIPressesEvent {
    let allPresses: [UIPress]
}

final class UIKeyCommand: NSObject {
    static let inputUpArrow = String(UnicodeScalar(NSUpArrowFunctionKey)!)
    static let inputDownArrow = String(UnicodeScalar(NSDownArrowFunctionKey)!)
    static let inputLeftArrow = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
    static let inputRightArrow = String(UnicodeScalar(NSRightArrowFunctionKey)!)

    let title: String
    let action: Selector
    let input: String?
    let modifierFlags: UIKeyModifierFlags
    var discoverabilityTitle: String?
    /// They all have it, seen before a view gets the key.
    var wantsPriorityOverSystemBehavior = false

    init(title: String = "", action: Selector, input: String, modifierFlags: UIKeyModifierFlags = []) {
        self.title = title
        self.action = action
        self.input = input
        self.modifierFlags = modifierFlags
    }

    convenience init(input: String, modifierFlags: UIKeyModifierFlags, action: Selector) {
        self.init(action: action, input: input, modifierFlags: modifierFlags)
    }

    fileprivate func matches(_ key: UIKey) -> Bool {
        guard let input, key.charactersIgnoringModifiers.lowercased() == input else { return false }
        var pressed = key.modifierFlags.intersection(.shortcut)
        // Shift is how some layouts type a question mark, and part of the key and not the shortcut.
        if input.count == 1, input.first?.isPunctuation == true, !modifierFlags.contains(.shift) { pressed.remove(.shift) }
        return pressed == modifierFlags
    }
}
