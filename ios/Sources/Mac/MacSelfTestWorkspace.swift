// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// Debug builds only: MacSelfTest's steps for Workspace. ios/Tools/workspace_test.py asks the
// code for what it wants; these go through the mouse and the keyboard, as real events. A view
// goes by its accessibility identifier, looked for in the window in front first. ID@X,Y is a place
// in it, X as a part of its width and Y in points from its top.
//
//   desk click|double|right ID      double and right as the mouse has them
//   desk drag ID DX DY              from its middle, down and to the right
//   desk key NAME                   as `key`, with cmd- too
//   desk type TEXT                  to whatever has the keyboard
//   desk pick TITLE                 an item of the menu that is open, or a menu under it
//   desk press TITLE                a button of the alert that is up
//   desk is KEY VALUE               the state has it, or gets there in time: mode, desktopCount,
//                                   windows and tabs (how many), front.tool, front.frame.0,
//                                   front.applet.text and so on, as WorkspaceTestHooks dumps it.
//                                   \n in VALUE is a new line
//   desk note KEY                   remembers a number
//   desk changed KEY BY             it is BY more than it was then, give or take 2
//   desk window close|minimize      what the main window's own buttons do
//   desk absent ID                  nothing by that name is on screen, such as a row of a menu
//   desk unselected                 no terminal on the screen has text selected
//   desk shot NAME                  a picture of the window, and of a sheet or popover as NAME-over

#if DEBUG
import AppKit
import WebKit

extension MacSelfTest {
    private static var openMenu: NSMenu?
    private static var noted: [String: Double] = [:]
    private static var watchesMenus = false

    static func desk(_ line: String) async {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        guard let verb = parts.first else { return }
        let argument = parts.count > 1 ? parts[1] : ""
        watchMenus()
        switch verb {
        case "click", "double", "right", "drag":
            await mouse(verb, argument)
        case "key":
            var flags: NSEvent.ModifierFlags = [], name = argument
            for (prefix, flag) in [("cmd-", NSEvent.ModifierFlags.command), ("ctrl-", .control), ("opt-", .option), ("shift-", .shift)]
            where name.hasPrefix(prefix) {
                name.removeFirst(prefix.count)
                flags.insert(flag)
            }
            let named: [String: (String, UInt16)] = ["return": ("\r", 36), "tab": ("\t", 48), "escape": ("\u{1B}", 53), "delete": ("\u{7F}", 51),
                                                     "left": ("\u{F702}", 123), "right": ("\u{F703}", 124), "down": ("\u{F701}", 125), "up": ("\u{F700}", 126)]
            let (text, code) = named[name] ?? (name, 0xFF)
            stroke(text, code, flags)
            await pause(0.1)
        case "type":
            for character in argument {
                stroke(String(character), 0xFF, [])
                await pause(0.02)
            }
        case "pick":
            await waitUntil { openMenu != nil }
            let titles = openMenu?.items.map(\.title) ?? []
            let picked = openMenu.map { pick(argument, in: $0) } ?? false
            check(picked, "desk \(line)" + (picked ? "" : ", of \(titles)"))
            // What was picked may open another.
            let old = openMenu
            old?.cancelTrackingWithoutAnimation()
            await waitUntil { openMenu == nil || openMenu !== old }
            await pause(0.2)
        case "press":
            func button() -> NSButton? {
                find(in: deskWindow?.attachedSheet?.contentView) { ($0 as? NSButton)?.title == argument } as? NSButton
            }
            await waitUntil { button() != nil }
            let found = button()
            found?.performClick(nil)
            check(found != nil, "desk \(line)")
            await waitUntil { deskWindow?.attachedSheet == nil }
        case "is":
            let bits = argument.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let want = (bits.count > 1 ? bits[1] : "").replacingOccurrences(of: "\\n", with: "\n")
            await waitUntil { state(bits[0]) == want }
            check(state(bits[0]) == want, "desk \(line), found \(state(bits[0]).debugDescription)")
        case "note":
            noted[argument] = Double(state(argument))
        case "changed":
            let bits = argument.split(separator: " ").map(String.init)
            guard bits.count == 2, let by = Double(bits[1]), let before = noted[bits[0]] else { return check(false, "desk \(line)") }
            func change() -> Double { (Double(state(bits[0])) ?? .infinity) - before }
            await waitUntil { abs(change() - by) <= 2 }
            check(abs(change() - by) <= 2, "desk \(line), by \(change())")
        case "window":
            if argument == "close" { deskWindow?.performClose(nil) } else { deskWindow?.miniaturize(nil) }
            let gone = { deskWindow?.isVisible != true || deskWindow?.isMiniaturized == true }
            await waitUntil(gone)
            check(gone(), "desk \(line)")
        case "absent":
            await waitUntil { deskView(argument) == nil }
            check(deskView(argument) == nil, "desk \(line)")
        case "unselected":
            // No terminal on the screen has text selected.
            func pages(_ view: NSView?) -> [WKWebView] {
                guard let view else { return [] }
                return (view as? WKWebView).map { [$0] } ?? view.subviews.flatMap(pages)
            }
            var found: [String] = []
            for page in pages(deskWindow?.contentView) {
                let text = try? await page.evaluateJavaScript("String(getSelection())") as? String
                if let text, !text.isEmpty { found.append(text) }
            }
            check(found.isEmpty, "desk unselected, found \(found)")
        case "shot":
            if let window = deskWindow, let folder {
                savePicture(of: window, to: folder.appendingPathComponent(argument + ".png"))
                for extra in popovers + [window.attachedSheet].compactMap({ $0 }) {
                    savePicture(of: extra, to: folder.appendingPathComponent(argument + "-over.png"))
                }
            }
        default:
            check(false, "no such step: desk \(line)")
        }
    }

    private static var deskWindow: NSWindow? { TerminalRootViewController.shared.mainWindow }

    private static var popovers: [NSWindow] {
        (deskWindow?.childWindows ?? []).filter { $0.isVisible && !($0 is NSOpenPanel) }
    }

    private static func watchMenus() {
        guard !watchesMenus else { return }
        watchesMenus = true
        for (name, opens) in [(NSMenu.didBeginTrackingNotification, true), (NSMenu.didEndTrackingNotification, false)] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
                MainActor.assumeIsolated {
                    let menu = note.object as? NSMenu
                    if opens { openMenu = menu } else if openMenu === menu { openMenu = nil }
                }
            }
        }
    }

    private static func pick(_ title: String, in menu: NSMenu) -> Bool {
        menu.update()
        for (index, item) in menu.items.enumerated() {
            if item.title == title, item.isEnabled {
                menu.performActionForItem(at: index)
                return true
            }
            if let submenu = item.submenu, pick(title, in: submenu) { return true }
        }
        return false
    }

    private static func waitUntil(_ good: () -> Bool) async {
        let end = Date().addingTimeInterval(5)
        while Date() < end, !good() { await pause(0.05) }
    }

    private static func find(in view: NSView?, _ good: (NSView) -> Bool) -> NSView? {
        guard let view, !view.isHidden else { return nil }
        if good(view) { return view }
        for child in view.subviews.reversed() {
            if let found = find(in: child, good) { return found }
        }
        return nil
    }

    private static func deskView(_ identifier: String) -> NSView? {
        let root = TerminalRootViewController.shared
        let good = { (view: NSView) in view.accessibilityIdentifier() == identifier }
        if let sheet = deskWindow?.attachedSheet { return find(in: sheet.contentView, good) }
        return find(in: root.workspace?.frontmostWindow(), good) ?? find(in: deskWindow?.contentView, good)
            ?? popovers.lazy.compactMap { find(in: $0.contentView, good) }.first
    }

    private static func mouse(_ verb: String, _ argument: String) async {
        let bits = argument.split(separator: " ").map(String.init)
        let named = bits.first?.split(separator: "@").map(String.init) ?? []
        guard let identifier = named.first else { return }
        await waitUntil { deskView(identifier) != nil }
        guard let view = deskView(identifier), let window = view.window else { return check(false, "desk \(verb) \(argument): not there") }
        // A hand can't click a menu that the window server hasn't shown yet. AppKit gives such a click to the window that
        // is seen in its place. Behind another app's windows nothing is seen, and then it doesn't.
        if NSApp.isActive { await waitUntil { window.occlusionState.contains(.visible) } }
        let place = named.count > 1 ? named[1].split(separator: ",").compactMap { Double($0) } : []
        let inside = place.count == 2 ? CGPoint(x: view.bounds.width * place[0], y: view.isFlipped ? place[1] : view.bounds.height - place[1])
                                      : CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        let start = view.convert(inside, to: nil)
        func send(_ type: NSEvent.EventType, _ point: CGPoint, clicks: Int = 1) {
            if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1) {
                NSApp.postEvent(event, atStart: false)
            }
        }
        switch verb {
        case "right":
            send(.rightMouseDown, start)
            send(.rightMouseUp, start)
        case "drag":
            guard bits.count == 3, let across = Double(bits[1]), let down = Double(bits[2]) else { return check(false, "desk drag \(argument)") }
            send(.leftMouseDown, start)
            for step in 1...8 {
                await pause(0.02)
                send(.leftMouseDragged, CGPoint(x: start.x + across * Double(step) / 8, y: start.y - down * Double(step) / 8))
            }
            send(.leftMouseUp, CGPoint(x: start.x + across, y: start.y - down))
        default:
            for clicks in 1...(verb == "double" ? 2 : 1) {
                send(.leftMouseDown, start, clicks: clicks)
                // As a hand does. SwiftUI can miss a release in the same instant.
                await pause(0.05)
                send(.leftMouseUp, start, clicks: clicks)
            }
        }
        await pause(0.3)
    }

    private static func stroke(_ text: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) {
        guard let window = deskWindow.map({ $0.attachedSheet ?? $0 }) else { return check(false, "no window") }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, characters: text,
                                            charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    /// One value of the dump, by its path. A list is how many it holds.
    private static func state(_ path: String) -> String {
        var value: Any? = WorkspaceTestHooks.state
        for (place, name) in path.split(separator: ".").map(String.init).enumerated() {
            if place == 0, name == "front" {
                value = ((value as? [String: Any])?["windows"] as? [[String: Any]])?.first { $0["front"] as? Bool == true }
            } else if let list = value as? [Any] {
                value = Int(name).flatMap { list.indices.contains($0) ? list[$0] : nil }
            } else {
                value = (value as? [String: Any])?[name]
            }
        }
        switch value {
        case let list as [Any]: return String(list.count)
        case let flag as Bool: return String(flag)
        case let number as CGFloat: return String(format: "%g", number)
        case let some?: return String(describing: some)
        case nil: return "nothing"
        }
    }
}
#endif
