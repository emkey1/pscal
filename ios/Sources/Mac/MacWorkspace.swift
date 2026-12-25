// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// What the main window holds: the tab bar, or Workspace. The iOS app's is a file of the same
// class, in TerminalRootViewController.

import Combine
import SwiftUI

@MainActor
final class TerminalRootViewController: UIViewController, ObservableObject {
    static let shared = TerminalRootViewController()
    static var activeInstance: TerminalRootViewController? { shared }

    @Published private(set) var workspace: WorkspaceViewController?
    /// For a turn after Workspace has gone. Its terminals are still leaving, and a session can
    /// only be in one place.
    @Published private(set) var isLeaving = false
    /// The main window, whichever of the two it shows.
    fileprivate(set) weak var mainWindow: NSWindow?
    private var hasStarted = false
    /// Workspace puts its windows up a turn or more after it starts, and then closes any applet
    /// the arrangement it brings back doesn't have. So an applet asked for sooner waits here.
    /// Nil once they are up.
    private var waitingApplets: [(identifier: String, path: String?)]?
    private var windowsUp: AnyCancellable?

    /// Once the window is there.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        WorkspaceTestHooks.installIfEnabled()
        if ProcessInfo.processInfo.environment["PSCALI_WORKSPACE_START"] == "1" || WorkspaceSettings.opensAtLaunch {
            enterWorkspace()
        }
    }

    /// Workspace is another way of showing the same sessions, so moving between it and the
    /// tab bar ends nothing.
    func enterWorkspace() {
        guard workspace == nil, !isLeaving else { return }
        waitingApplets = []
        windowsUp = NotificationCenter.default.publisher(for: .workspaceDesktopsDidChange).first()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.openWaitingApplets() }
            }
        let controller = WorkspaceViewController()
        controller.leaveHandler = { [weak self] in
            self?.leaveWorkspace()
        }
        addChild(controller)
        view.fill(with: controller.view)
        controller.didMove(toParent: self)
        MacUIKitEvents.keyRouter = controller
        TerminalTabManager.shared.keyRouter = controller
        workspace = controller
    }

    /// For the menu bar and the tour: an applet, in Workspace, which starts if it isn't on screen.
    /// `path` is a file for it to open, the VM's.
    func openApplet(_ identifier: String, path: String? = nil) {
        enterWorkspace()
        guard let workspace else { return }
        if waitingApplets == nil {
            workspace.open(tool: identifier, path: path)
        } else {
            waitingApplets?.append((identifier, path))
        }
    }

    private func openWaitingApplets() {
        let applets = waitingApplets ?? []
        waitingApplets = nil
        applets.forEach { workspace?.open(tool: $0.identifier, path: $0.path) }
    }

    func leaveWorkspace() {
        guard let controller = workspace else { return }
        windowsUp = nil
        waitingApplets = nil
        MacUIKitEvents.keyRouter = nil
        TerminalTabManager.shared.keyRouter = nil
        controller.tearDownWindows()
        controller.willMove(toParent: nil)
        controller.view.removeFromSuperview()
        controller.removeFromParent()
        isLeaving = true
        workspace = nil
        DispatchQueue.main.async {
            self.isLeaving = false
            NotificationCenter.default.post(name: .terminalInputFocusRequested, object: nil)
        }
    }
}

struct MacRootView: View {
    @ObservedObject private var root = TerminalRootViewController.shared
    @ObservedObject private var welcome = MacWelcome.shared

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if root.workspace != nil {
                    WorkspaceSurface()
                } else if root.isLeaving {
                    Color.clear
                } else {
                    TerminalTabsRootView()
                }
            }
            .frame(minWidth: 480, minHeight: 320)
            if let step = welcome.step {
                Divider()
                TourPanelHost(index: step)
                    .frame(width: MacWelcome.panelWidth)
            }
        }
        .background(MainWindowReader())
        .onAppear {
            root.start()
            welcome.showAtFirstLaunch()
        }
        .sheet(isPresented: $welcome.showsSheet, onDismiss: welcome.sheetClosed) { WelcomeSheet() }
    }
}

private struct MainWindowReader: NSViewRepresentable {
    private final class Reader: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { TerminalRootViewController.shared.mainWindow = window }
        }
    }

    func makeNSView(context: Context) -> NSView { Reader() }
    func updateNSView(_ view: NSView, context: Context) {}
}

private struct WorkspaceSurface: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view: UIView = TerminalRootViewController.shared.view
        view.translatesAutoresizingMaskIntoConstraints = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
