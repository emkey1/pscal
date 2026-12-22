// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0

import AppKit
import SwiftUI

@main
struct PscalMacApp: App {
    @NSApplicationDelegateAdaptor(PscalMacAppDelegate.self) private var appDelegate

    var body: some Scene {
        // One window: the runtime has one first tab, and a second window would show it twice.
        Window("PSCAL", id: "main") {
            TerminalTabsRootView()
                .frame(minWidth: 480, minHeight: 320)
        }
        .defaultSize(width: 960, height: 640)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Tab") { _ = TerminalTabManager.shared.openShellTab() }
                    .keyboardShortcut("t")
                Button("Close Tab") { TerminalTabManager.shared.closeSelectedTab() }
                    .keyboardShortcut("w")
                Divider()
                Button("Show Home in Finder") {
                    NSWorkspace.shared.open(AppPaths.documents.appendingPathComponent("home", isDirectory: true))
                }
            }
        }
    }
}

final class PscalMacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        openInitialTabs()
#if DEBUG
        MacSelfTest.startIfAsked()
#endif
    }

    /// The tabs beyond the first that the user has set to open at launch.
    private func openInitialTabs() {
        let wanted = TerminalFontSettings.clampInitialTabCount(TerminalFontSettings.shared.initialTabCount)
        for _ in 1..<max(1, wanted) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                _ = TerminalTabManager.shared.openShellTab(restoreProfileDefaults: true)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
