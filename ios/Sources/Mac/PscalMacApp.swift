// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0

import AppKit
import SwiftUI

@main
struct PscalMacApp: App {
    @NSApplicationDelegateAdaptor(PscalMacAppDelegate.self) private var appDelegate
    @ObservedObject private var root = TerminalRootViewController.shared

    var body: some Scene {
        // One window: the runtime has one first tab, and a second window would show it twice.
        Window("PSCAL", id: "main") {
            MacRootView()
        }
        .defaultSize(width: 960, height: 640)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { MacSettingsWindow.show() }
                    .keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("New Tab") { inWorkspace("t") ?? { _ = TerminalTabManager.shared.openShellTab() }() }
                    .keyboardShortcut("t")
#if PSCAL_MAC_HOST_SHELL
                Button("New Mac Shell Tab") { TerminalTabManager.shared.openHostShellTab() }
                    .keyboardShortcut("t", modifiers: [.command, .shift])
#endif
                Button("Close Tab") { closeTabOrWindow() }
                    .keyboardShortcut("w")
                Divider()
                Button("Show Home in Finder") {
                    NSWorkspace.shared.open(AppPaths.documents.appendingPathComponent("home", isDirectory: true))
                }
            }
            CommandGroup(after: .textEditing) {
                Button("Find…") { PscalMacAppDelegate.terminalInFront?.find() }
                    .keyboardShortcut("f")
            }
            CommandGroup(before: .toolbar) {
                Button("Bigger") { inWorkspace("+") ?? changeFontSize(by: 1) }
                    .keyboardShortcut("+")
                Button("Smaller") { inWorkspace("-") ?? changeFontSize(by: -1) }
                    .keyboardShortcut("-")
                Button("Default Size") { inWorkspace("0") ?? appearance.updatePointSize(14) }
                    .keyboardShortcut("0")
                Divider()
                Button("Scroll to Top") { page(.scrollToTop) }
                    .keyboardShortcut(.home)
                Button("Scroll to Bottom") { page(.scrollToBottom) }
                    .keyboardShortcut(.end)
                Button("Clear Scrollback") { page(.clearScrollback) }
                    .keyboardShortcut("k")
                Divider()
            }
            CommandGroup(replacing: .sidebar) {}
            CommandMenu("Apps") { AppsMenu(inWorkspace: root.workspace != nil) }
            CommandMenu("Explore") {
                Button("Open in Code Explorer…") { CodeExplorerWindow.pick() }
                    .keyboardShortcut("o")
                Button("Compile Again") { CodeExplorerWindow.front?.compile() }
                    .keyboardShortcut("b")
                Divider()
                Button("Run Step by Step") { CodeExplorerWindow.front?.startRun() }
                    .keyboardShortcut("r")
                Button("Step One Instruction") { CodeExplorerWindow.front?.step(.instruction) }
                    .keyboardShortcut("'")
                Button("Step to the Next Line") { CodeExplorerWindow.front?.step(.line) }
                    .keyboardShortcut(";")
                Button("Step Over") { CodeExplorerWindow.front?.step(.over) }
                    .keyboardShortcut(";", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .help) {
                WelcomeMenu()
                Divider()
                Button("App Diagnostics") { MacDiagnosticsWindow.show() }
                Link("PSCAL on GitHub", destination: URL(string: "https://github.com/emkey1/pscal")!)
            }
            CommandGroup(before: .windowList) {
                Button("Show Next Tab") { inWorkspace("]", shift: true) ?? TerminalTabManager.shared.selectTab(offset: 1) }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
                Button("Show Previous Tab") { inWorkspace("[", shift: true) ?? TerminalTabManager.shared.selectTab(offset: -1) }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                ForEach(1..<10) { number in
                    Button("Tab \(number)") { inWorkspace(String(number)) ?? TerminalTabManager.shared.selectTab(number: number) }
                        .keyboardShortcut(KeyEquivalent(Character(String(number))))
                }
                Divider()
            }
        }
    }

    private var appearance: TerminalTabAppearanceSettings { TerminalTabManager.shared.selectedTab.appearanceSettings }

    private func changeFontSize(by points: CGFloat) {
        appearance.updatePointSize(appearance.pointSize + points)
    }

    /// Workspace's own meaning for a command, or nil for the tab bar's.
    private func inWorkspace(_ key: String, shift: Bool = false) -> Void? {
        MacUIKitEvents.sendCommand(key, shift: shift) ? () : nil
    }

    /// Command-W in Settings or a program's window closes that window.
    private func closeTabOrWindow() {
        if MacUIKitEvents.sendCommand("w") { return }
        if let front = NSApp.keyWindow, front !== TerminalRootViewController.shared.viewIfLoaded?.window, front !== PscalMacAppDelegate.terminalInFront?.window {
            front.performClose(nil)
        } else {
            TerminalTabManager.shared.closeSelectedTab()
        }
    }

    private func page(_ command: HtermTerminalController.PageCommand) {
        TerminalTabManager.shared.selectedController?.perform(command)
    }
}

/// Workspace, and what runs in it: the iOS app's Applets list, group by group.
private struct AppsMenu: View {
    let inWorkspace: Bool
    @Environment(\.openWindow) private var openWindow
    private var root: TerminalRootViewController { .shared }

    var body: some View {
        Button(inWorkspace ? "Back to Tabs" : "Start Workspace") {
            // Asked again: the shortcut may find a button from before the menu was last opened.
            if root.workspace != nil {
                root.leaveWorkspace()
            } else {
                showMainWindow(openWindow)
                root.enterWorkspace()
            }
        }
        .keyboardShortcut("w", modifiers: [.command, .control])
        ForEach(WorkspaceToolRegistry.menuGroups, id: \.title) { group in
            Divider()
            ForEach(group.items, id: \.self) { identifier in
                Button(WorkspaceToolRegistry.title(for: identifier)) {
                    showMainWindow(openWindow)
                    root.openApplet(identifier)
                }
            }
        }
        Divider()
        Button("Code Explorer…") { CodeExplorerWindow.pick() }
    }
}

/// The Help menu's own items, first in it.
private struct WelcomeMenu: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Welcome to PSCAL") {
            showMainWindow(openWindow)
            MacWelcome.shared.showsSheet = true
        }
        Button("PSCAL Tour") {
            showMainWindow(openWindow)
            MacWelcome.shared.startTour()
        }
        Button("Guides") {
            showMainWindow(openWindow)
            MacWelcome.showGuides()
        }
    }
}

/// It may be behind another, in the Dock, or closed while a Code Explorer is still open.
@MainActor private func showMainWindow(_ openWindow: OpenWindowAction) {
    if let window = TerminalRootViewController.shared.mainWindow, window.isMiniaturized { window.deminiaturize(nil) }
    openWindow(id: "main")
}

final class PscalMacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        NotificationCenter.default.addObserver(self, selector: #selector(programWindowClosed),
                                               name: Notification.Name("PSCALProgramWindowClosed"), object: nil)
        // A key held down repeats, as an editor in a terminal needs, and doesn't offer accents.
        UserDefaults.standard.register(defaults: ["ApplePressAndHoldEnabled": false])
        // AppKit cancels a click on a SwiftUI button when anything but its own loop has taken an
        // event, and SDL does that all the time a program's window is open. Every click in the
        // app's other windows was lost then, and one more after the program had ended.
        UserDefaults.standard.register(defaults: ["NSGestureRecognizerCancelOnDetectedTrackingLoop": false])
        MainActor.assumeIsolated { KeysAhead.start() }
        openInitialTabs()
#if DEBUG
        MacSelfTest.startIfAsked()
#endif
    }

    /// The terminal that's showing, whether or not it has the keyboard.
    @MainActor static var terminalInFront: HtermMacContainerView? {
        TerminalTabManager.shared.selectedController?.webView.superview as? HtermMacContainerView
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

    /// When a program's window goes, the one it was started from is next, not whichever of ours
    /// lies behind it.
    @MainActor @objc private func programWindowClosed() {
        Self.terminalInFront?.window?.makeKeyAndOrderFront(nil)
        Self.terminalInFront?.requestKeyboardFocus()
    }

    @MainActor func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        UIApplication.shared.prepareToQuit()
    }

    @MainActor func applicationWillTerminate(_ notification: Notification) { MacWelcome.shared.appWillQuit() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
