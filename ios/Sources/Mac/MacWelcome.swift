// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// What a newcomer sees: a sheet that says what PSCAL is for, over the main window the first time
// it opens, and a tour in a panel beside the terminal, whose buttons do what they describe. Both
// are in the Help menu.

import AppKit
import SwiftUI

@MainActor
final class MacWelcome: ObservableObject {
    static let shared = MacWelcome()
    /// Scripts that work the app pass this as an argument, so they don't meet the sheet.
    static let seenKey = "com.pscal.welcome.seen"
    static let panelWidth: CGFloat = 340

    @Published var showsSheet = false
    /// The step the tour is at, from 0, or nil while its panel is closed.
    @Published private(set) var step: Int?
    /// How much wider the main window was made for the panel.
    private var widened: CGFloat = 0

    func showAtFirstLaunch() {
        if !UserDefaults.standard.bool(forKey: Self.seenKey) { showsSheet = true }
    }

    func sheetClosed() {
#if DEBUG
        if MacSelfTest.isRunning { return }
#endif
        UserDefaults.standard.set(true, forKey: Self.seenKey)
    }

    func startTour() {
        showsSheet = false
        if step == nil { widenWindow() }
        step = 0
    }

    func go(to index: Int) {
        guard step != nil, TourStep.all.indices.contains(index) else { return }
        step = index
    }

    func endTour() {
        guard step != nil else { return }
        step = nil
        guard widened > 0, let window = TerminalRootViewController.shared.mainWindow, !window.styleMask.contains(.fullScreen) else { return }
        var frame = window.frame
        frame.size.width = max(frame.width - widened, window.minSize.width)
        window.setFrame(frame, display: true)
        widened = 0
    }

    /// The window's size is remembered from one launch to the next, and shouldn't be with room for
    /// a panel that won't be there.
    func appWillQuit() { endTour() }

    /// The panel goes beside the terminal, not over it, as far as the screen has room.
    private func widenWindow() {
        widened = 0
        guard let window = TerminalRootViewController.shared.mainWindow, !window.styleMask.contains(.fullScreen),
              let screen = window.screen?.visibleFrame else { return }
        var frame = window.frame
        let width = max(frame.width, min(frame.width + Self.panelWidth, screen.width))
        widened = width - frame.width
        frame.size.width = width
        frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - width))
        window.setFrame(frame, display: true)
    }

    // MARK: What the buttons do

    /// In a new tab, or a new terminal window in Workspace, with the command typed at its prompt.
    static func run(_ command: String, title: String) {
        if let workspace = TerminalRootViewController.shared.workspace {
            workspace.openNewTerminalWindow(runningOnce: command, title: title)
        } else {
            _ = TerminalTabManager.shared.openShellTab(runningOnce: command, title: title)
        }
    }

    static func showGuides() {
        TerminalRootViewController.shared.openApplet(WorkspaceToolRegistry.markdown, path: "/home/Docs/README.md")
    }

    static func showExamplesInFinder() {
        NSWorkspace.shared.open(AppPaths.documents.appendingPathComponent("home/Examples", isDirectory: true))
    }
}

// MARK: - The sheet

struct WelcomeSheet: View {
    @ObservedObject var welcome = MacWelcome.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 76, height: 76)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Welcome to PSCAL")
                        .font(.largeTitle.bold())
                    Text("Write a program, and see how it really runs.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("PSCAL is a place to learn how programming languages work. A compiler turns your program into instructions for a virtual machine, and here you can look at every step.")
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
            }
            .padding(.bottom, 22)

            CompilerStages()
                .padding(.bottom, 22)

            HStack(alignment: .top, spacing: 20) {
                point("chevron.left.forwardslash.chevron.right", "Learn a language",
                      "Pascal, C-like CLike, object-oriented Rea and Aether, with more than 250 examples to run and change.")
                point("list.bullet.indent", "Look inside",
                      "The Code Explorer steps through a program and shows what each line became.")
                point("macwindow.on.rectangle", "Make it a place to work",
                      "A shell, editors, a file manager and a desktop of windows. Nothing to install.")
            }
            .padding(.bottom, 24)

            HStack {
                Text("You can come back to this from the Help menu.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Skip the Tour") { welcome.showsSheet = false }
                    .keyboardShortcut(.cancelAction)
                    .clickMark("Skip the Tour")
                Button("Take the Tour") { welcome.startTour() }
                    .keyboardShortcut(.defaultAction)
                    .clickMark("Take the Tour")
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 780)
    }

    private func point(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// One line of Pascal, as the compiler takes it, in what `pascal --dump-bytecode` really gives.
private struct CompilerStages: View {
    private let stages: [(name: String, text: String)] = [
        ("Source", "y := x * 7;"),
        ("Tokens", "y   :=\nx   *\n7   ;"),
        ("Syntax tree", ":=\n├ y\n└ *\n  ├ x\n  └ 7"),
        ("Bytecode", "GET_GSLOT x\nPUSH_IMM_I8 7\nMULTIPLY\n⋯"),
        ("Running", "x is 6\ny is 42"),
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(stages.indices, id: \.self) { index in
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.caption.bold())
                        .foregroundStyle(.tertiary)
                        .padding(.top, 62)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(stages[index].name)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(stages[index].text)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Color(red: 1, green: 0.65, blue: 0.1))
                        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(.black))
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A line of source becomes tokens, then a syntax tree, then bytecode, which the virtual machine runs.")
    }
}

// MARK: - The tour

struct TourAction: Identifiable {
    let title: String
    /// The command it types, or a word about what it does.
    var detail = ""
    var isCommand = false
    let perform: @MainActor () -> Void
    var id: String { title }

    static func run(_ title: String, tab: String, _ command: String) -> TourAction {
        TourAction(title: title, detail: command, isCommand: true) { MacWelcome.run(command, title: tab) }
    }
}

struct TourStep {
    let symbol: String
    let title: String
    let text: String
    let actions: [TourAction]
    /// Said last, in smaller type.
    let note: String

    @MainActor static let all: [TourStep] = {
        var steps = [
            TourStep(symbol: "terminal", title: "The terminal",
                     text: "Type a command, press Return, and the answer appears under it. These buttons open a new tab and type for you.",
                     actions: [
                        .run("Look at a program", tab: "Source", "cat Examples/pascal/base/hello"),
                        .run("Run it", tab: "Hello", "pascal Examples/pascal/base/hello"),
                     ],
                     note: "The files here are PSCAL's own, apart from the rest of your Mac. File > Show Home in Finder opens them. ⌘T opens a tab and ⌘W closes it."),
            TourStep(symbol: "chevron.left.forwardslash.chevron.right", title: "The languages",
                     text: "Each has a command of the same name, followed by the program's file. They all compile to the same bytecode, for the same virtual machine.",
                     actions: [
                        .run("Pascal, the classic for learning", tab: "Pascal", "pascal Examples/pascal/base/CistercianNumerals"),
                        .run("CLike, with C's syntax", tab: "CLike", "clike Examples/clike/base/fibonacci_native"),
                        .run("Rea, with classes and objects", tab: "Rea", "rea Examples/rea/base/polymorphism"),
                        .run("Aether, made for AI models to write", tab: "Aether", "aether Examples/aether/base/barnsley_fern"),
                        .run("A game in a window of its own", tab: "Breakout", "pascal Examples/pascal/sdl/Breakout"),
                     ],
                     note: "The shell is a language too: exsh, which runs bash scripts. To write a program, type vi hello.pas, or use MotePad."),
            TourStep(symbol: "list.bullet.indent", title: "See inside a program",
                     text: "The Code Explorer shows a program's source, tokens, syntax tree and bytecode side by side. Pick a line to see what it became. Then press ⌘R to run it one step at a time, and watch the stack and the variables change.",
                     actions: [
                        TourAction(title: "Explore a small program", detail: "A counter with two methods, in Rea") {
                            CodeExplorerWindow.show(path: "/home/Examples/rea/base/method_demo")
                        },
                     ],
                     note: "For a Pascal, CLike or Rea program of your own: Explore > Open in Code Explorer (⌘O), or type explore and its name."),
            TourStep(symbol: "macwindow.on.rectangle", title: "Workspace and its apps",
                     text: "Workspace is a desktop inside this window. Your terminals become windows on it, beside apps for files, text, pictures, music and more. They are all in the Apps menu.",
                     actions: [
                        TourAction(title: "Open the File Manager", detail: "Starts Workspace if it isn't there") {
                            TerminalRootViewController.shared.openApplet(WorkspaceToolRegistry.fileManager)
                        },
                        TourAction(title: "Write something in MotePad", detail: "A text editor with menus") {
                            TerminalRootViewController.shared.openApplet(WorkspaceToolRegistry.motePad)
                        },
                        TourAction(title: "Go back to tabs", detail: "Your terminals keep running") {
                            TerminalRootViewController.shared.leaveWorkspace()
                        },
                     ],
                     note: "⌃⌘W goes in and out. The round button in its corner has more: other desktops, and your own shortcuts."),
        ]
#if PSCAL_MAC_HOST_SHELL
        steps.append(
            TourStep(symbol: "laptopcomputer", title: "Your Mac's own shell",
                     text: "PSCAL's shell stays among its own files. A Mac Shell tab is the other kind: the shell your Mac has in Terminal, with your real files and programs.",
                     actions: [
                        TourAction(title: "Open a Mac Shell tab", detail: "Also ⇧⌘T") {
                            TerminalRootViewController.shared.leaveWorkspace()
                            // A session can only be in one place, and Workspace's are still leaving.
                            DispatchQueue.main.async { TerminalTabManager.shared.openHostShellTab() }
                        },
                     ],
                     note: "Take care there: a command that deletes a file deletes the real one."))
#endif
        steps.append(
            TourStep(symbol: "books.vertical", title: "Examples and guides",
                     text: "There are more than 250 example programs in Examples, by language, and guides to each language in Docs. Both are in PSCAL's home.",
                     actions: [
                        TourAction(title: "Read the guides", detail: "Opens the list in Workspace") { MacWelcome.showGuides() },
                        TourAction(title: "Show the examples in Finder", detail: "The base and sdl folders are for text and graphics") {
                            MacWelcome.showExamplesInFinder()
                        },
                        .run("How PSCAL teaches compilers", tab: "Guide", "md Docs/the_pitch.md"),
                     ],
                     note: "That's the tour. It's in the Help menu whenever you want it again."))
        return steps
    }()
}

/// A click on a window that isn't in front only brings it there. After a step has opened a game or
/// the Code Explorer, that would take two clicks for the tour's next button, so its panel takes the
/// first.
struct TourPanelHost: NSViewRepresentable {
    let index: Int

    private final class Host: NSHostingView<TourPanel> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    func makeNSView(context: Context) -> NSView {
        let host = Host(rootView: TourPanel(index: index))
        host.sizingOptions = []
        return host
    }

    func updateNSView(_ view: NSView, context: Context) {
        (view as? Host)?.rootView = TourPanel(index: index)
    }
}

private struct TourPanel: View {
    @ObservedObject var welcome = MacWelcome.shared
    let index: Int

    private var step: TourStep { TourStep.all[index] }
    private var isLast: Bool { index == TourStep.all.count - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Tour: \(index + 1) of \(TourStep.all.count)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button { welcome.endTour() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Close the tour")
                    .accessibilityLabel("Close the tour")
                    .clickMark("Close the tour")
            }
            .padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: step.symbol)
                        .font(.system(size: 30))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    Text(step.title)
                        .font(.title2.bold())
                    Text(step.text)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) {
                        ForEach(step.actions) { action in TourButton(action: action) }
                    }
                    Text(step.note)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(index)
            Divider().padding(.vertical, 12)
            HStack {
                Button("Back") { welcome.go(to: index - 1) }
                    .disabled(index == 0)
                    .clickMark("Back")
                Spacer()
                if isLast {
                    Button("Done") { welcome.endTour() }
                        .clickMark("Done")
                } else {
                    Button("Next") { welcome.go(to: index + 1) }
                        .buttonStyle(.borderedProminent)
                        .clickMark("Next")
                }
            }
            .controlSize(.large)
        }
        .padding(18)
        .frame(width: MacWelcome.panelWidth)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct TourButton: View {
    let action: TourAction
    @State private var isHovered = false

    var body: some View {
        Button { action.perform() } label: {
            HStack(spacing: 10) {
                Image(systemName: action.isCommand ? "play.circle.fill" : "arrow.up.forward.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(action.title)
                    Text(action.detail)
                        .font(action.isCommand ? .system(size: 11, design: .monospaced) : .caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading)
            .padding(10)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(isHovered ? 0.12 : 0.06)))
        }
        .buttonStyle(.plain)
        .clickMark(action.title)
        .onHover { isHovered = $0 }
    }
}

// MARK: - For the scripts that work the app

private extension View {
    /// SwiftUI's buttons are no views a script could find, so a Debug build puts one behind.
    @ViewBuilder func clickMark(_ title: String) -> some View {
#if DEBUG
        background(ClickMark(identifier: "welcome." + title.replacingOccurrences(of: " ", with: "_")))
#else
        self
#endif
    }
}

#if DEBUG
private struct ClickMark: NSViewRepresentable {
    let identifier: String

    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { view.setAccessibilityIdentifier(identifier) }
}
#endif
