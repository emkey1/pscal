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
//   type TEXT      types the characters, and logs one that did not get to the program
//   key NAME       return, tab, escape, delete, up, down, left, right, f1 to f12;
//                  with ctrl- or opt- or shift- before it, or a single letter
//   pagefocus      the page takes the keyboard, as WebKit does it when the window comes forward,
//                  with no time to give it back before the next step
//   wait SECONDS
//   until SECONDS TEXT   waits for TEXT on the terminal's screen, and fails the run without it
//   absent TEXT    fails the run if TEXT is on the screen
//   shot NAME      NAME.png of the terminal, NAME.txt of its text, NAME-window.png of the window
//   menu TITLE     picks a menu item by its title
//   click COLUMN ROW   the mouse button on that cell of the terminal, from 0
//   links N ADDRESS    N links have been opened so far, and ADDRESS was the last
//   clip TEXT      puts TEXT on the clipboard, which is the test's own and not the user's;
//                  ?TEXT says what must be on it, and ? alone that it is empty
//   losepage N     ends the process of tab N's page, as the system does when it needs the memory,
//                  and waits for the next page
//   resize W H
//   grid SECONDS   waits for the page's "ROWS COLUMNS" on the screen, as stty size prints them
//   tabs N TITLE   how many tabs, and the title of the one in front
//   sdl SECONDS    waits for an SDL program's window; the steps below go to it
//   post TEXT      its keys, through the application's event queue as the window server's come
//   sdlshot NAME   a picture of it
//   sdlclose       its close button
//   nosdl SECONDS  waits until it is gone
//   lag SECONDS LIMIT   how long the main thread was ever away in that time; fails over LIMIT ms
//   copyslow MICROSECONDS    from here the app's own copy of the screen takes this long over each 4 KB,
//                  as on a busy Mac
//   waited KB      no more of this tab's output than that was ever read and not yet on that copy
//   host NAME PATH ARGS...   starts a program of the Mac on a terminal of its own
//   hosttype TEXT  types at it; \r and \u{3} as in Swift are written <cr> and <c-LETTER>
//   hostuntil SECONDS TEXT   waits for it to print TEXT
//   hostslow MICROSECONDS    from here each piece of its output takes this long, as on a busy Mac
//   hostsize W H
//   hostclose
//   hostended SECONDS STATUS
//   explorer open PATH      a program of the VM's in the Code Explorer, until it has compiled
//   explorer line N         picks a line of it; token N and node STAGE N the Nth from 0
//   explorer marked PANE N  at least N rows are marked in tokens, bytecode or a tree's STAGE;
//                           with 0, none
//   explorer show PANE      in the middle column; `tree STAGE [drawn]`, and bytecode or data on the right
//   explorer shot NAME      a picture of its window
//   explorer run            starts the program, stopped at its first instruction
//   explorer go COMMAND     step, line, over, out, run, pause, `until N` or `to N`, until it stops
//   explorer slowly N       goes on by line until N instructions have run, then holds
//   explorer at N...        the program is stopped at line N, or another given; 0 for at its end
//   explorer value NAME TEXT  a local of the routine it is in, or a global, holds TEXT
//   explorer output TEXT    its terminal shows TEXT; type TEXT types a line there
//   explorer interrupt      Ctrl-C there, which ends it
//   explorer stop           puts the running program away; close closes the window
//   explorer local OP NAME  an instruction OP uses the variable NAME
//   panel up|gone          a panel for picking a folder is on the screen, or none is
//   labels N               every control in the windows on the screen has a name to be read out, and
//                          there are at least N of them
//   welcome sheet|tour N|none       what of the welcome is up: the sheet, or the tour at step N from 1
//   welcome press TITLE     clicks a button of the sheet or the panel
//   desk ...       works Workspace, see MacSelfTestWorkspace
//   quit

#if DEBUG
import AppKit
import WebKit

@MainActor
enum MacSelfTest {
    static var folder: URL?
    private static var failures = 0
    private(set) static var pickedFolder: URL?
#if PSCAL_MAC_HOST_SHELL
    private static var host: PSCALHostShell?
#endif
    private static var hostText = ""
    nonisolated(unsafe) private static var hostSlow: UInt32 = 0
    private static var hostStatus: Int32?

    static var isRunning: Bool { folder != nil }

    static func startIfAsked() {
        guard let path = ProcessInfo.processInfo.environment["PSCAL_MAC_SELFTEST"], !path.isEmpty else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        folder = url
        guard let script = try? String(contentsOf: url.appendingPathComponent("script"), encoding: .utf8) else {
            log("no script")
            return
        }
        watchOrdering()
        // The user's clipboard keeps what is on it.
        HtermMacContainerView.pasteboard = .withUniqueName()
        Task { @MainActor in
            for line in script.split(separator: "\n") where !line.hasPrefix("#") {
                await run(String(line))
            }
            log("DONE failures=\(failures)")
            quit()
        }
    }

    /// From the run loop, as a menu's Quit is. Called straight from the script's task, the main
    /// queue stands still, and an app that saves a draft before it goes never hears that it's saved.
    private static func quit() {
        HtermMacContainerView.pasteboard.releaseGlobally()
        RunLoop.main.perform { MainActor.assumeIsolated { NSApp.terminate(nil) } }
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

    private static func screenText(of view: WKWebView? = nil) async -> String {
        guard let web = view ?? web else { return "" }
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
            // A key that is lost is either lost here, before the program, or behind it.
            for (place, character) in argument.enumerated() {
                let before = HtermMacContainerView.delivered
                press(String(character), keyCode: 0xFF)
                await pause(0.01)
                if HtermMacContainerView.delivered == before, !KeysAhead.areWaiting {
                    log("key \(place) \(character) was not delivered in time: key window \(NSApp.keyWindow?.title ?? "none"), "
                        + "active \(NSApp.isActive), first responder \(window?.firstResponder.map { String(describing: type(of: $0)) } ?? "none")\n  "
                        + HtermMacContainerView.trace.joined(separator: "\n  "))
                }
            }
        case "key":
            key(argument)
        case "pagefocus":
            check(window?.makeFirstResponder(web) != nil && window?.firstResponder !== terminal, line)
        case "wait":
            await pause(Double(argument) ?? 1)
        case "until":
            let bits = argument.split(separator: " ", maxSplits: 1).map(String.init)
            guard bits.count == 2 else { return }
            let start = Date(), end = start.addingTimeInterval(Double(bits[0]) ?? 5)
            var looks: [String] = []
            while Date() < end {
                let asked = Date()
                let found = await screenText().contains(bits[1])
                // What the page was like each time, to tell what kept it if this took long.
                let output = TerminalTabManager.shared.selectedController?.outputMetrics()
                looks.append(String(format: "%.2f+%.2f", asked.timeIntervalSince(start), Date().timeIntervalSince(asked))
                    + " \(output?.pendingBytes ?? -1)" + (output?.isLoaded == true ? "" : " not loaded")
                    + (window?.occlusionState.contains(.visible) == true ? "" : " covered"))
                if found {
                    log("ok: \(line)")
                    if Date().timeIntervalSince(start) > 3 { log("slow: \(line): " + looks.joined(separator: ", ")) }
                    return
                }
                await pause(0.1)
            }
            failures += 1
            log("slow: \(line): " + looks.joined(separator: ", "))
            log("FAIL: \(line)\n" + (await screenText()))
        case "absent":
            if await screenText().contains(argument) {
                failures += 1
                log("FAIL: \(line)")
            } else {
                log("ok: \(line)")
            }
        case "grid": // "ROWS COLUMNS" of the page, as stty size says it, shows on the screen in time.
            let size = "[term.screenSize.height, term.screenSize.width].join(' ')"
            let end = Date().addingTimeInterval(Double(argument) ?? 5)
            var want = "", found = false
            while Date() < end, !found {
                want = await withCheckedContinuation { done in
                    web?.evaluateJavaScript("(function(){var term = window.term || window.pscal.term; return \(size);})()") { value, _ in
                        done.resume(returning: value as? String ?? "no page")
                    } ?? done.resume(returning: "no page")
                }
                found = await screenText().contains(want)
                await pause(0.1)
            }
            check(found, "grid \(want)")
        case "tabs": // How many there are, and the title of the one in front.
            let bits = argument.split(separator: " ", maxSplits: 1).map(String.init)
            let manager = TerminalTabManager.shared
            let end = Date().addingTimeInterval(5)
            func good() -> Bool { String(manager.tabs.count) == bits.first && manager.selectedTab.title == bits.last }
            while Date() < end, !good() { await pause(0.05) }
            check(good(), "\(line), found \(manager.tabs.count) \(manager.selectedTab.title)")
        case "shot":
            await shoot(argument)
        case "menu":
            menu(argument)
        case "desk":
            await desk(argument)
        case "welcome":
            await welcome(argument)
        case "labels":
            // SwiftUI makes its part of the tree only once somebody asks from outside, as VoiceOver does. It is
            // enough that the app asks about itself, which needs no permission.
            await withCheckedContinuation { done in
                DispatchQueue.global().async {
                    var role: AnyObject?
                    _ = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(getpid()), kAXRoleAttribute as CFString, &role)
                    done.resume()
                }
            }
            await pause(0.5)
            var seen = 0, met: Set<ObjectIdentifier> = [], nameless: [String] = []
            for window in NSApp.windows where window.isVisible {
                look(at: window, in: window.title, seen: &seen, met: &met, nameless: &nameless)
            }
            check(nameless.isEmpty && seen >= Int(argument) ?? 1,
                  "\(line): \(seen) controls of \(met.count) things" + nameless.map { "\n  no name: " + $0 }.joined())
        case "resize":
            let size = argument.split(separator: " ").compactMap { Double($0) }
            if size.count == 2 { window?.setContentSize(NSSize(width: size[0], height: size[1])) }
        case "sdl", "nosdl":
            let end = Date().addingTimeInterval(Double(argument) ?? 5)
            while Date() < end, (sdlWindow != nil) != (parts[0] == "sdl") { await pause(0.05) }
            check((sdlWindow != nil) == (parts[0] == "sdl"), line)
        case "post":
            for character in argument {
                post(String(character))
                await pause(0.07)
            }
        case "sdlshot":
            sdlShot(argument)
        case "diagnostics":
            await diagnostics()
        case "sdlclose":
            sdlWindow?.performClose(nil)
        case "lag":
            let bits = argument.split(separator: " ").compactMap { Double($0) }
            let end = Date().addingTimeInterval(bits.first ?? 1)
            var worst = 0.0, total = 0.0, count = 0.0
            while Date() < end {
                let asked = Date()
                await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
                let away = Date().timeIntervalSince(asked) * 1000
                worst = max(worst, away)
                total += away
                count += 1
                await pause(0.003)
            }
            check(worst <= (bits.last ?? 100), "\(line): worst \(Int(worst)) ms, mean \(Int(total / max(count, 1))) ms")
        case "copyslow":
            TerminalBuffer.pauseForTesting = UInt32(argument) ?? 0
        case "waited":
            guard case .shellSession(let session) = TerminalTabManager.shared.selectedTab.kind else {
                return check(false, "\(line): not a tab that counts")
            }
            let most = session.peakWaitingOutputBytes / 1024
            check(most <= Int(argument) ?? 0, "\(line): \(most) KB")
#if PSCAL_MAC_HOST_SHELL
        case "host":
            let words = argument.split(separator: " ").map(String.init)
            hostText = ""
            hostSlow = 0
            hostStatus = nil
            host = PSCALHostShell(arguments: words,
                                  environment: ProcessInfo.processInfo.environment.filter { ["HOME", "PATH", "USER"].contains($0.key) }
                                      .merging(["TERM": "xterm-256color"]) { $1 },
                                  directory: NSTemporaryDirectory(), columns: 100, rows: 30,
                                  output: { data in
                                      if hostSlow > 0 { usleep(hostSlow) }
                                      DispatchQueue.main.async { hostText += String(decoding: data, as: UTF8.self) }
                                  },
                                  ended: { hostStatus = $0 })
            check(host != nil, "host pid \(host?.pid ?? -1)")
        case "hosttype":
            var text = argument.replacingOccurrences(of: "<cr>", with: "\r")
            for letter in "abcdefghijklmnopqrstuvwxyz" {
                text = text.replacingOccurrences(of: "<c-\(letter)>", with: String(UnicodeScalar(letter.asciiValue! - 96)))
            }
            host?.write(Data(text.utf8))
        case "hostslow":
            hostSlow = UInt32(argument) ?? 0
        case "hostsize":
            let size = argument.split(separator: " ").compactMap { Int32($0) }
            if size.count == 2 { host?.setColumns(size[0], rows: size[1]) }
        case "hostclose":
            host?.close()
        case "hostuntil", "hostended":
            let bits = argument.split(separator: " ", maxSplits: 1).map(String.init)
            guard bits.count == 2 else { return }
            let end = Date().addingTimeInterval(Double(bits[0]) ?? 5)
            func good() -> Bool { parts[0] == "hostuntil" ? hostText.contains(bits[1]) : hostStatus == Int32(bits[1]) }
            while Date() < end, !good() { await pause(0.05) }
            check(good(), line + (good() ? "" : " status \(String(describing: hostStatus))\n" + hostText))
#endif
        case "clip": // Puts text on the test's own clipboard, or with ? says what must be on it.
            if HtermMacContainerView.pasteboard.name == .general {
                check(false, "clip: this is the user's clipboard")
            } else if argument.hasPrefix("?") {
                let want = argument.dropFirst().trimmingCharacters(in: .whitespaces)
                await pause(0.3)
                let got = HtermMacContainerView.pasteboard.string(forType: .string) ?? "(nothing)"
                check(want.isEmpty ? got == "(nothing)" : got.contains(want), "clip has \(got.prefix(300).debugDescription), want \(want)")
            } else {
                HtermMacContainerView.pasteboard.clearContents()
                if !argument.isEmpty {
                    HtermMacContainerView.pasteboard.setString(argument.replacingOccurrences(of: "\\n", with: "\n"), forType: .string)
                }
            }
        case "drag": // From one cell to another, as "column row column row", from 0.
            let cell = argument.split(separator: " ").compactMap { Double($0) }
            if cell.count == 4 { await drag(cell) }
        case "click":
            let cell = argument.split(separator: " ").compactMap { Double($0) }
            if cell.count == 2 { await drag(cell + cell) }
        case "links":
            func opened() -> String { "\(TerminalLink.openedForTesting.count) \(TerminalLink.openedForTesting.last ?? "")" }
            let end = Date().addingTimeInterval(5)
            while Date() < end, opened() != argument { await pause(0.05) }
            // One more than there should be comes late too.
            await pause(0.3)
            check(opened() == argument, "\(line), found \(opened())")
        case "wheel":
            wheel(Int32(argument) ?? 0)
        case "mark":
            terminal?.setMarkedText(argument, selectedRange: NSRange(location: 0, length: 0),
                                    replacementRange: NSRange(location: NSNotFound, length: 0))
        case "insert":
            terminal?.insertText(argument, replacementRange: NSRange(location: NSNotFound, length: 0))
        case "caret": // The input method is told a place on the row and column given.
            let cell = argument.split(separator: " ").compactMap { Double($0) }
            if cell.count == 2, let terminal, let window, let size = await cellSize() {
                let rect = terminal.convert(window.convertFromScreen(terminal.firstRect(forCharacterRange: NSRange(), actualRange: nil)), from: nil)
                let column = rect.minX / size.width, row = (terminal.bounds.height - rect.maxY) / size.height
                check(abs(column - cell[0]) < 1 && abs(row - cell[1]) < 1, "caret at \(column) \(row), want \(argument)")
            }
        case "menus": // Every shortcut once.
            var seen: [String: String] = [:]
            func list(_ menu: NSMenu) {
                menu.update()
                for item in menu.items {
                    if !item.keyEquivalent.isEmpty, !item.isHidden {
                        let key = "\(item.keyEquivalentModifierMask.rawValue) \(item.keyEquivalent.debugDescription)"
                        if let other = seen[key] { check(false, "\(item.title) and \(other) share \(key)") }
                        seen[key] = item.title
                    }
                    log("menu \(menu.title) > \(item.title) \(item.keyEquivalent.debugDescription)")
                    if let submenu = item.submenu { list(submenu) }
                }
            }
            NSApp.mainMenu.map(list)
        case "front": // "terminal" or a window's title.
            let first = NSApp.orderedWindows.first(where: \.isVisible)
            log(windows())
            check(argument == "terminal" ? first === terminal?.window : first?.title == argument,
                  "\(line), found \(first?.title ?? "none")")
        case "raise":
            // A click on a window makes it the key window too. Only in front of the key one, it goes
            // behind the next that AppKit makes key when that one closes.
            let raised = NSApp.windows.first { $0.title == argument }
            raised?.makeKeyAndOrderFront(nil)
            check(raised != nil, line + ", " + windows())
        case "pick": // Answers the open panel with a folder, or with no name its Cancel. The panel is
            // another process's, so its button can't be pressed from here.
            let end = Date().addingTimeInterval(8)
            func panel() -> NSOpenPanel? { NSApp.windows.first { $0.isVisible && $0 is NSOpenPanel } as? NSOpenPanel }
            while Date() < end, panel() == nil { await pause(0.1) }
            guard let open = panel() else { check(false, line + ": no panel"); return }
            pickedFolder = argument.isEmpty ? nil : URL(fileURLWithPath: argument, isDirectory: true)
            open.cancel(nil)
            while Date() < end, panel() != nil { await pause(0.1) }
            pickedFolder = nil
            check(panel() == nil, line)
        case "panel":
            let end = Date().addingTimeInterval(8)
            func isUp() -> Bool { NSApp.windows.contains { $0.isVisible && $0 is NSOpenPanel } }
            while Date() < end, isUp() != (argument == "up") { await pause(0.1) }
            check(isUp() == (argument == "up"), line)
        case "command":
            press(argument, keyCode: 0xFF, flags: .command)
        case "find":
            window?.firstResponder.map { log("find typed into \(type(of: $0))") }
            for character in argument { press(String(character), keyCode: 0xFF); await pause(0.05) }
        case "js": // An expression in the page and what it must come to.
            let bits = argument.components(separatedBy: " => ")
            guard bits.count == 2, let web else { return }
            let got: String = await withCheckedContinuation { done in
                web.evaluateJavaScript("String(\(bits[0]))") { value, error in
                    done.resume(returning: (value as? String) ?? String(describing: error))
                }
            }
            check(got == bits[1], "\(bits[0]) is \(got), want \(bits[1])")
        case "losepage":
            let tabs = TerminalTabManager.shared.tabs
            guard let number = Int(argument), tabs.indices.contains(number - 1),
                  let controller = WorkspaceTestHooks.htermController(tabs[number - 1]),
                  WorkspaceTestHooks.losePage(of: tabs[number - 1]) else {
                check(false, line)
                return
            }
            // Until the next page is up nothing may ask: WebKit doesn't answer for one that is gone.
            for loaded in [false, true] {
                let end = Date().addingTimeInterval(10)
                while controller.isLoaded != loaded, Date() < end { await pause(0.05) }
                check(controller.isLoaded == loaded, "\(line): \(loaded ? "another is up" : "it is gone")")
            }
        case "explorer":
            await explorer(argument)
        case "settings":
            if let shown = MacSettingsWindow.window, shown.isVisible, let view = shown.contentView,
               let folder, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(argument + ".png"))
                log("ok: settings \(shown.title)")
                shown.close()
            } else {
                check(false, "settings window")
            }
        case "quit": // The last step: run.sh sees whether the app goes.
            log("DONE failures=\(failures)")
            quit()
        default:
            log("unknown step: \(line)")
        }
    }

    private static func explorer(_ argument: String) async {
        let words = argument.split(separator: " ").map(String.init)
        if words.first == "open", words.count == 2 {
            CodeExplorerWindow.show(path: words[1])
            guard let model = CodeExplorerWindow.open.last?.model else { return check(false, "explorer window") }
            let end = Date().addingTimeInterval(10)
            while Date() < end, model.compiling { await pause(0.05) }
            check(!model.compiling && model.path == words[1], "explorer \(argument): \(model.program.tokens.count) tokens, "
                + "\(model.program.trees.count) trees, \(model.program.code?.instructions.count ?? 0) instructions, \(model.messages)")
            return
        }
        guard let (window, model) = CodeExplorerWindow.open.last, let first = words.first else { return check(false, "explorer window") }
        if first == "run" || first == "go" || first == "slowly" {
            let rest = words.dropFirst()
            if first == "run" {
                model.startRun()
            } else if first == "slowly" {
                model.pace = 0.05
                model.runSlowly(.line)
            } else if rest.first == "until", let line = Int(rest.dropFirst().first ?? "") {
                model.run(toLine: line)
            } else if rest.first == "to", let at = Int(rest.dropFirst().first ?? "") {
                model.run(toInstruction: at)
            } else if let step = CodeExplorerModel.Step(rawValue: rest.first == "step" ? "step" : rest.first ?? "") {
                model.step(step)
            }
            if rest.last == "nowait" { return }
            let end = Date().addingTimeInterval(10)
            let enough = Int(rest.last ?? "") ?? 0
            while Date() < end, model.runs || model.slowly {
                if first == "slowly", (model.state?.step ?? 0) >= enough { model.hold() }
                await pause(0.02)
            }
            if model.state?.ended == true { await pause(0.3) } // the shell around it ends too
            return check(model.run != nil && !model.runs, "explorer \(argument): \(model.state?.step ?? -1) run, line \(model.state?.line ?? 0)")
        }
        if first == "stop" || first == "close" {
            let run = model.run
            first == "stop" ? model.stopRun() : window.close()
            await pause(1.5)
            // Its two pipes go with it.
            let left = ["states", "steps"].filter { FileManager.default.fileExists(atPath: AppPaths.documents.path + "/tmp/explorer-\(run?.session.sessionId ?? 0).\($0)") }
            return check(run?.session.exitStatus != nil && left.isEmpty, "explorer \(argument), ended with \(run?.session.exitStatus ?? -1), left \(left)")
        }
        if first == "interrupt" { // as Ctrl-C in its terminal
            model.run?.session.send("\u{03}")
            for _ in 0..<60 where !model.exited { await pause(0.05) }
            return check(model.exited, "explorer interrupt, ended with \(model.run?.session.exitStatus ?? -1)")
        }
        guard words.count > 1 else { return check(false, "explorer \(argument)") }
        let number = Int(words.last ?? "") ?? 0
        switch words[0] {
        case "line": model.pick(line: number)
        case "token": model.pick(token: model.program.tokens[number])
        case "node":
            guard let tree = model.program.trees.first(where: { $0.stage == words[1] }) else { return check(false, argument) }
            model.pick(node: number, of: tree)
        case "marked":
            let count: Int
            switch words[1] {
            case "tokens": count = model.program.tokens.filter(model.isMarked).count
            case "bytecode": count = model.program.code?.instructions.filter(model.isMarked).count ?? 0
            default: count = model.program.trees.first { $0.stage == words[1] }?.nodes.filter(model.isMarked).count ?? 0
            }
            check(number == 0 ? count == 0 : count >= number, "explorer \(argument), found \(count)")
        case "at":
            check(number == 0 ? model.exited && model.state?.ended == true
                              : model.isStopped && words.dropFirst().contains { Int($0) == model.state?.line },
                  "explorer \(argument), at \(model.state?.line ?? 0)")
        case "value":
            let places = (model.state?.frames?.last?.locals ?? []) + (model.state?.globals ?? [])
            let found = places.first { $0.name?.lowercased() == words[1].lowercased() }?.value
            check(found == words.dropFirst(2).joined(separator: " "), "explorer \(argument), found \(found ?? "nothing")")
        case "local":
            let code = model.program.code
            check(code?.instructions.contains { $0.op == words[1] && code?.local(of: $0)?.lowercased() == words[2].lowercased() } == true, "explorer \(argument)")
        case "type":
            model.run?.session.send(words.dropFirst().joined(separator: " ") + "\r")
        case "output":
            let text = words.dropFirst().joined(separator: " ")
            guard let terminal = model.run?.session.htermController.webView else { return check(false, "explorer \(argument)") }
            for _ in 0..<40 {
                if await screenText(of: terminal).contains(text) { break }
                await pause(0.05)
            }
            let shown = await screenText(of: terminal)
            check(shown.contains(text), "explorer \(argument)" + (shown.contains(text) ? "" : ", shows [\(shown)]"))
        case "show":
            guard let pane = CodeExplorerModel.Pane(rawValue: words[1]) else { return check(false, "explorer \(argument)") }
            if pane == .tokens || pane == .tree { model.middle = pane } else { model.right = pane }
            if words.count > 2 { model.stage = words[2] }
            model.drawn = words.last == "drawn"
        case "shot":
            await pause(0.8)
            guard let folder, let view = window.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            window.effectiveAppearance.performAsCurrentDrawingAppearance {
                NSColor.windowBackgroundColor.setFill()
                view.bounds.fill()
            }
            NSGraphicsContext.restoreGraphicsState()
            view.cacheDisplay(in: view.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(words[1] + ".png"))
            // A web view isn't in that picture.
            guard let terminal = model.run?.session.htermController.webView else { return }
            let image: NSImage? = await withCheckedContinuation { done in terminal.takeSnapshot(with: nil) { image, _ in done.resume(returning: image) } }
            if let tiff = image?.tiffRepresentation {
                try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent(words[1] + "-terminal.png"))
            }
        default: check(false, "explorer \(argument)")
        }
    }

    static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private static func key(_ name: String) {
        var flags: NSEvent.ModifierFlags = []
        var rest = name
        // Which side an Option key is on is in the low bits.
        let left = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | UInt(NX_DEVICELALTKEYMASK))
        let right = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | UInt(NX_DEVICERALTKEYMASK))
        for (prefix, flag) in [("ctrl-", NSEvent.ModifierFlags.control), ("ropt-", right), ("opt-", left), ("shift-", .shift)]
        where rest.hasPrefix(prefix) {
            rest.removeFirst(prefix.count)
            flags.insert(flag)
        }
        func function(_ code: Int) -> String { String(UnicodeScalar(UInt32(code))!) }
        let named: [String: (String, UInt16)] = [
            "return": ("\r", 36), "tab": ("\t", 48), "escape": ("\u{1B}", 53), "delete": ("\u{7F}", 51),
            "up": (function(NSUpArrowFunctionKey), 126), "down": (function(NSDownArrowFunctionKey), 125),
            "pageup": (function(NSPageUpFunctionKey), 116), "pagedown": (function(NSPageDownFunctionKey), 121),
            "home": (function(NSHomeFunctionKey), 115), "end": (function(NSEndFunctionKey), 119),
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
                // The app's own loop asks this of every key, and these don't come from there.
                if type == .keyDown, KeysAhead.keep(event) { continue }
                window.sendEvent(event)
            }
        }
    }

    private static var terminal: HtermMacContainerView? { PscalMacAppDelegate.terminalInFront }

    private static func cellSize() async -> NSSize? {
        guard let web else { return nil }
        return await withCheckedContinuation { done in
            web.evaluateJavaScript("exports.getCharacterSize()") { value, _ in
                let side = (value as? [NSNumber] ?? []).map(\.doubleValue)
                done.resume(returning: side.count == 2 ? NSSize(width: side[0], height: side[1]) : nil)
            }
        }
    }

    private static func drag(_ cell: [Double]) async {
        guard let terminal, let window, let size = await cellSize() else { return }
        func place(_ column: Double, _ row: Double) -> NSPoint {
            terminal.convert(NSPoint(x: (column + 0.1) * size.width + 2,
                                     y: terminal.bounds.height - (row + 0.5) * size.height - 2), to: nil)
        }
        let from = place(cell[0], cell[1]), to = place(cell[2], cell[3])
        let steps = 8
        for step in 0...(steps + 1) {
            let part = min(1, Double(step) / Double(steps))
            let type: NSEvent.EventType = step == 0 ? .leftMouseDown : step > steps ? .leftMouseUp : .leftMouseDragged
            if let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part),
                                              modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                              clickCount: 1, pressure: step > steps ? 0 : 1) {
                // Not through the window, which keeps a click for itself while the app is behind.
                switch type {
                case .leftMouseDown: web?.mouseDown(with: event)
                case .leftMouseUp: web?.mouseUp(with: event)
                default: web?.mouseDragged(with: event)
                }
            }
            await pause(0.03)
        }
    }

    private static func wheel(_ lines: Int32) {
        guard let web, let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0),
              let window, let screen = NSScreen.screens.first else { return }
        // Over the middle of the window, counted from the top of the screen.
        // The event has no window, so what it calls the screen is taken for the window.
        event.location = CGPoint(x: window.frame.width / 2, y: screen.frame.maxY - window.frame.height / 2)
        guard let scroll = NSEvent(cgEvent: event) else { return }
        web.scrollWheel(with: scroll)
    }

    /// The calls that led here, without the first few, which are this and what asked for it.
    static func callers() -> String {
        Thread.callStackSymbols.dropFirst(3).prefix(9).map { line in
            // "3   AppKit   0x000 -[NSWindow makeKeyWindow] + 12"
            let words = line.split(separator: " ").dropFirst().filter { !$0.hasPrefix("0x") }
            return String(words.dropLast(2).joined(separator: " ").prefix(70))
        }.joined(separator: " < ")
    }

    /// Logs who puts a window in front or makes it the key one, and what comes of it.
    private static func watchOrdering() {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                     NSWindow.didChangeOcclusionStateNotification,
                     NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            center.addObserver(forName: name, object: nil, queue: nil) { note in
                log("\(name.rawValue) \((note.object as? NSWindow)?.title ?? "")")
            }
        }
        for name in ["orderWindow:relativeTo:", "makeKeyWindow"] {
            let selector = NSSelectorFromString(name)
            guard let method = class_getInstanceMethod(NSWindow.self, selector) else { continue }
            let old = method_getImplementation(method)
            func say(_ window: NSWindow, _ how: String) {
                log("\(how) \(window.title)[\(type(of: window)) \(window.windowNumber)]: " + callers())
            }
            if name == "makeKeyWindow" {
                let new: @convention(block) (NSWindow) -> Void = { window in
                    say(window, "makeKey")
                    unsafeBitCast(old, to: (@convention(c) (NSWindow, Selector) -> Void).self)(window, selector)
                }
                method_setImplementation(method, imp_implementationWithBlock(new))
            } else {
                let new: @convention(block) (NSWindow, Int, Int) -> Void = { window, place, other in
                    say(window, "order \(place) \(other)")
                    unsafeBitCast(old, to: (@convention(c) (NSWindow, Selector, Int, Int) -> Void).self)(window, selector, place, other)
                }
                method_setImplementation(method, imp_implementationWithBlock(new))
            }
        }
    }

    private static func windows() -> String {
        "windows, active \(NSApp.isActive): " + NSApp.orderedWindows.map {
            "\($0.title)[\(type(of: $0)) \($0.windowNumber) level \($0.level.rawValue)\($0.isVisible ? "" : " hidden")\($0.isKeyWindow ? " key" : "")]"
        }.joined(separator: ", ")
    }

    static func check(_ good: Bool, _ what: String) {
        if !good { failures += 1 }
        log((good ? "ok: " : "FAIL: ") + what)
    }

    private static var sdlWindow: NSWindow? {
        NSApp.windows.first { $0.isVisible && NSStringFromClass(type(of: $0)).hasPrefix("SDL") }
    }

    private static func post(_ text: String) {
        guard let window = sdlWindow else {
            log("no SDL window")
            return
        }
        // SDL goes by the key's place on the keyboard.
        let codes: [String: UInt16] = ["a": 0, "s": 1, "d": 2, "f": 3, "x": 7, "c": 8, "q": 12, "w": 13, "e": 14, " ": 49]
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                                            timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil,
                                            characters: text, charactersIgnoringModifiers: text,
                                            isARepeat: false, keyCode: codes[text] ?? 0) {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    /// The window server's picture of our own window, which needs no permission. The SDK no longer
    /// declares the function.
    /// Runs them from the window, as its default button does, then again for the report's text.
    private static func diagnostics() async {
        guard let folder, let window = MacDiagnosticsWindow.window,
              let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                         windowNumber: window.windowNumber, context: nil, characters: "\r",
                                         charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)
        else {
            check(false, "diagnostics window")
            return
        }
        check(window.performKeyEquivalent(with: key), "diagnostics button")
        await pause(8)
        _ = capture(window, as: "diagnostics")
        let report = await MacDiagnosticsWindow.report()
        try? report.write(to: folder.appendingPathComponent("diagnostics.txt"), atomically: true, encoding: .utf8)
        check(report.contains("Overall: PASS"), "diagnostics report")
        window.close()
    }

    /// One of the app's own windows as the window server has it, every layer included.
    /// Behind a locked screen WebKit lets go of the terminal's page after a few seconds, and it's
    /// missing here; `shot` also takes the page's own picture, which isn't.
    private static func capture(_ window: NSWindow?, as name: String) -> CGImage? {
        guard let folder, let window else { return nil }
        return savePicture(of: window, to: folder.appendingPathComponent(name + ".png"))
    }

    @discardableResult
    static func savePicture(of window: NSWindow, to file: URL) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, 8, UInt32(window.windowNumber), 1)?.takeRetainedValue()
        else { return nil }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: file)
        return image
    }

    private static func sdlShot(_ name: String) {
        guard let window = sdlWindow, let image = capture(window, as: name) else {
            check(false, "sdlshot \(name)")
            return
        }
        log("sdlshot \(name) \(image.width)x\(image.height) key \(window.isKeyWindow)")
    }

    private static func welcome(_ line: String) async {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        let model = MacWelcome.shared
        let main = TerminalRootViewController.shared.mainWindow
        if parts.first == "press", parts.count > 1 {
            await desk("click welcome." + parts[1].replacingOccurrences(of: " ", with: "_"))
            return
        }
        let end = Date().addingTimeInterval(5)
        func state() -> String {
            if main?.attachedSheet != nil { return "sheet" }
            return model.step.map { "tour \($0 + 1)" } ?? "none"
        }
        while Date() < end, state() != line { await pause(0.05) }
        check(state() == line, "welcome \(line), found \(state())")
    }

    /// What VoiceOver walks through. SwiftUI's things answer the same questions without saying that they do.
    private static func look(at thing: Any, in place: String, depth: Int = 0, seen: inout Int,
                             met: inout Set<ObjectIdentifier>, nameless: inout [String]) {
        guard depth < 90, let element = thing as? NSObject, !(element is WKWebView),
              (element as? NSView)?.isHidden != true, met.insert(ObjectIdentifier(element)).inserted else { return }
        func ask(_ question: String, _ other: NSObject? = nil) -> Any? {
            let element = other ?? element
            let selector = NSSelectorFromString(question)
            guard element.responds(to: selector) else { return nil }
            return element.perform(selector)?.takeUnretainedValue()
        }
        func text(_ question: String) -> String? { (ask(question) as? String).flatMap { $0.isEmpty ? nil : $0 } }
        let caption = ask("accessibilityTitleUIElement") as? NSObject
        let said = text("accessibilityLabel") ?? text("accessibilityTitle") ?? caption.flatMap { ask("accessibilityValue", $0) as? String }
        let role = text("accessibilityRole") ?? ""
        let controls: [NSAccessibility.Role] = [.button, .popUpButton, .menuButton, .checkBox, .radioButton, .slider, .textField,
                                                .textArea, .comboBox, .image, .incrementor, .colorWell, .disclosureTriangle, .link]
        // A window's own three buttons, and what a scroll bar is made of, have a kind that says what they are.
        if controls.contains(NSAccessibility.Role(rawValue: role)), !element.className.hasPrefix("_NSTheme"),
           !element.className.contains("ScrollerPart") {
            seen += 1
            if said == nil {
                nameless.append("\(role) in \(place), \(element.className), "
                    + "value \(ask("accessibilityValue").map { String(describing: $0).prefix(40) } ?? "none"), "
                    + "identifier \(text("accessibilityIdentifier") ?? "none")")
            }
        }
        // A view that is nothing by itself may answer for what is in it only through its own views.
        var children = ask("accessibilityChildren") as? [Any] ?? []
        if let window = element as? NSWindow, let content = window.contentView { children.append(content) }
        if children.isEmpty, let view = element as? NSView { children = view.subviews }
        for child in children {
            look(at: child, in: said.map { place + " / " + $0.prefix(30) } ?? place, depth: depth + 1, seen: &seen, met: &met,
                 nameless: &nameless)
        }
    }

    private static func menu(_ title: String) {
        func search(_ menu: NSMenu) -> Bool {
            menu.update()
            // SwiftUI brings a title up to date when the menu opens.
            menu.delegate?.menuNeedsUpdate?(menu)
            for (index, item) in menu.items.enumerated() {
                if item.title == title {
                    // Items like Copy go to the first responder of the key window, and an app
                    // started in the background has none.
                    if item.target == nil, let action = item.action, NSApp.keyWindow == nil,
                       let responder = window?.firstResponder, responder.tryToPerform(action, with: item) {
                        return true
                    }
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
        guard let folder, let web else {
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
        _ = capture(window, as: name + "-window")
        log("shot \(name) first responder \(String(describing: window?.firstResponder.map { type(of: $0) }))")
    }
}
#endif
