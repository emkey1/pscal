// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// Debug builds only: works the app from a script, as a person at the keyboard would.
//
// PSCAL_MAC_SELFTEST names a folder with a file `script` in it, one step a line. The app sends
// itself real key events, through the window and the first responder, and leaves pictures of
// itself and what it logged in the same folder. It needs no permission to watch the screen,
// and works in a window that is behind others.
//
//   type TEXT      types the characters
//   key NAME       return, tab, escape, delete, up, down, left, right, f1 to f12;
//                  with ctrl- or opt- or shift- before it, or a single letter
//   wait SECONDS
//   until SECONDS TEXT   waits for TEXT on the terminal's screen, and fails the run without it
//   absent TEXT    fails the run if TEXT is on the screen
//   shot NAME      NAME.png of the terminal, NAME.txt of its text, NAME-window.png of the window
//   menu TITLE     picks a menu item by its title
//   resize W H
//   quit

#if DEBUG
import AppKit
import WebKit

@MainActor
enum MacSelfTest {
    private static var folder: URL?
    private static var failures = 0

    static func startIfAsked() {
        guard let path = ProcessInfo.processInfo.environment["PSCAL_MAC_SELFTEST"], !path.isEmpty else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        folder = url
        guard let script = try? String(contentsOf: url.appendingPathComponent("script"), encoding: .utf8) else {
            log("no script")
            return
        }
        Task { @MainActor in
            for line in script.split(separator: "\n") where !line.hasPrefix("#") {
                await run(String(line))
            }
            log("DONE failures=\(failures)")
            NSApp.terminate(nil)
        }
    }

    private static func log(_ text: String) {
        guard let url = folder?.appendingPathComponent("log") else { return }
        let line = Data((String(format: "%.2f ", ProcessInfo.processInfo.systemUptime) + text + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
            try? handle.close()
        } else {
            try? line.write(to: url)
        }
    }

    private static var window: NSWindow? {
        NSApp.windows.first { $0.isVisible && !($0 is NSPanel) && find(HtermMacContainerView.self, in: $0.contentView) != nil }
    }

    private static func find<T: NSView>(_ type: T.Type, in view: NSView?) -> T? {
        guard let view, !view.isHidden else { return nil }
        if let found = view as? T { return found }
        for child in view.subviews.reversed() {
            if let found = find(type, in: child) { return found }
        }
        return nil
    }

    private static var web: TerminalWebView? {
        (window?.firstResponder as? NSView).flatMap { find(TerminalWebView.self, in: $0) }
            ?? find(TerminalWebView.self, in: window?.contentView)
    }

    private static func screenText() async -> String {
        guard let web else { return "" }
        let script = """
        (function () {
          var t = window.term || (window.pscal && window.pscal.term);
          if (!t) { return 'NO TERM'; }
          var out = [], top = t.scrollbackRows_ ? t.scrollbackRows_.length : 0;
          for (var i = 0; i < t.screenSize.height; i++) { out.push(t.getRowText(top + i)); }
          return out.join('\\n');
        })()
        """
        return await withCheckedContinuation { done in
            web.evaluateJavaScript(script) { value, error in
                done.resume(returning: (value as? String) ?? "ERROR \(String(describing: error))")
            }
        }
    }

    private static func run(_ line: String) async {
        let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let argument = parts.count > 1 ? parts[1] : ""
        switch parts[0] {
        case "type":
            for character in argument {
                press(String(character), keyCode: 0xFF)
                await pause(0.01)
            }
        case "key":
            key(argument)
        case "wait":
            await pause(Double(argument) ?? 1)
        case "until":
            let bits = argument.split(separator: " ", maxSplits: 1).map(String.init)
            guard bits.count == 2 else { return }
            let end = Date().addingTimeInterval(Double(bits[0]) ?? 5)
            while Date() < end {
                if await screenText().contains(bits[1]) {
                    log("ok: \(line)")
                    return
                }
                await pause(0.1)
            }
            failures += 1
            log("FAIL: \(line)\n" + (await screenText()))
        case "absent":
            if await screenText().contains(argument) {
                failures += 1
                log("FAIL: \(line)")
            } else {
                log("ok: \(line)")
            }
        case "shot":
            await shoot(argument)
        case "menu":
            menu(argument)
        case "resize":
            let size = argument.split(separator: " ").compactMap { Double($0) }
            if size.count == 2 { window?.setContentSize(NSSize(width: size[0], height: size[1])) }
        case "quit":
            NSApp.terminate(nil)
        default:
            log("unknown step: \(line)")
        }
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func key(_ name: String) {
        var flags: NSEvent.ModifierFlags = []
        var rest = name
        for (prefix, flag) in [("ctrl-", NSEvent.ModifierFlags.control), ("opt-", .option), ("shift-", .shift)]
        where rest.hasPrefix(prefix) {
            rest.removeFirst(prefix.count)
            flags.insert(flag)
        }
        func function(_ code: Int) -> String { String(UnicodeScalar(UInt32(code))!) }
        let named: [String: (String, UInt16)] = [
            "return": ("\r", 36), "tab": ("\t", 48), "escape": ("\u{1B}", 53), "delete": ("\u{7F}", 51),
            "up": (function(NSUpArrowFunctionKey), 126), "down": (function(NSDownArrowFunctionKey), 125),
            "left": (function(NSLeftArrowFunctionKey), 123), "right": (function(NSRightArrowFunctionKey), 124),
        ]
        if let (text, code) = named[rest] {
            press(text, keyCode: code, flags: flags)
        } else if rest.hasPrefix("f"), let number = Int(rest.dropFirst()) {
            press(function(NSF1FunctionKey + number - 1), keyCode: 0xFF, flags: flags)
        } else {
            press(rest, keyCode: 0xFF, flags: flags)
        }
    }

    private static func press(_ text: String, keyCode: UInt16, flags: NSEvent.ModifierFlags = []) {
        guard let window else {
            log("no window")
            return
        }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                                            timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil,
                                            characters: text, charactersIgnoringModifiers: text,
                                            isARepeat: false, keyCode: keyCode) {
                window.sendEvent(event)
            }
        }
    }

    private static func menu(_ title: String) {
        func search(_ menu: NSMenu) -> Bool {
            menu.update()
            for (index, item) in menu.items.enumerated() {
                if item.title == title {
                    menu.performActionForItem(at: index)
                    return true
                }
                if let submenu = item.submenu, search(submenu) { return true }
            }
            return false
        }
        if let main = NSApp.mainMenu, search(main) {
            log("ok: menu \(title)")
        } else {
            failures += 1
            log("FAIL: no menu item \(title)")
        }
    }

    private static func shoot(_ name: String) async {
        guard let folder, let web, let content = window?.contentView else {
            failures += 1
            log("FAIL: shot \(name), no terminal")
            return
        }
        try? (await screenText()).write(to: folder.appendingPathComponent(name + ".txt"), atomically: true, encoding: .utf8)
        let image: NSImage? = await withCheckedContinuation { done in
            web.takeSnapshot(with: nil) { image, _ in done.resume(returning: image) }
        }
        if let tiff = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
            try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        }
        if let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
            content.cacheDisplay(in: content.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?
                .write(to: folder.appendingPathComponent(name + "-window.png"))
        }
        log("shot \(name) first responder \(String(describing: window?.firstResponder.map { type(of: $0) }))")
    }
}
#endif
