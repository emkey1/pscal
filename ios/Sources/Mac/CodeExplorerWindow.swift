// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The Code Explorer's windows, one to a program, from the Explore menu or `explore FILE`.

import AppKit
import SwiftUI

@MainActor
enum CodeExplorerWindow {
    private(set) static var open: [(window: NSWindow, model: CodeExplorerModel)] = []
    private static var closing: NSObjectProtocol?

    static var front: CodeExplorerModel? { open.first { $0.window === NSApp.keyWindow }?.model }

    /// `path` is the VM's.
    static func show(path: String) {
        if let shown = open.first(where: { $0.model.path == path }) {
            shown.model.compile()
            shown.window.makeKeyAndOrderFront(nil)
            return
        }
        let model = CodeExplorerModel(path: path)
        let window = NSWindow(contentViewController: NSHostingController(rootView: CodeExplorerView(model: model)))
        window.title = model.name
        window.subtitle = "Code Explorer"
        window.styleMask = [.titled, .closable, .resizable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 1180, height: 720))
        window.contentMinSize = NSSize(width: 760, height: 320)
        window.center()
        if let last = open.last { window.setFrameOrigin(NSPoint(x: last.window.frame.minX + 24, y: last.window.frame.minY - 24)) }
        open.append((window, model))
        if closing == nil {
            closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
                MainActor.assumeIsolated {
                    guard let index = open.firstIndex(where: { $0.window === note.object as? NSWindow }) else { return }
                    open.remove(at: index).model.close()
                }
            }
        }
        window.makeKeyAndOrderFront(nil)
    }

    static func pick() {
        let panel = NSOpenPanel()
        panel.message = "Choose a Pascal, CLike or Rea program in PSCAL's own folder."
        panel.directoryURL = AppPaths.documents.appendingPathComponent("home", isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let root = AppPaths.documents.resolvingSymlinksInPath().path
        let chosen = url.resolvingSymlinksInPath().path
        if chosen.hasPrefix(root + "/") {
            show(path: String(chosen.dropFirst(root.count)))
        } else {
            let alert = NSAlert()
            alert.messageText = "\(url.lastPathComponent) isn't in PSCAL's folder"
            alert.informativeText = "The compilers run in PSCAL's own system and see only its files. Copy the program there first: File ▸ Show Home in Finder opens it."
            alert.runModal()
        }
    }
}

/// `explore FILE`. The shell doesn't wait for the window.
@_cdecl("pscalRuntimeExplore")
func pscalRuntimeExplore(_ path: UnsafePointer<CChar>?) -> Int32 {
    guard let path = path.map({ String(cString: $0) }) else { return -EINVAL }
    DispatchQueue.main.async { CodeExplorerWindow.show(path: path) }
    return 0
}
