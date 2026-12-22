// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The Settings window, and the settings only a Mac has.

import AppKit
import SwiftUI

/// Which Option keys send Escape first, as Meta does, instead of typing what the layout has
/// on them.
enum OptionAsMeta: String, CaseIterable, Identifiable {
    case left, both, neither

    static let defaultsKey = "com.pscal.terminal.mac.optionAsMeta"

    static var current: OptionAsMeta {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(OptionAsMeta.init) ?? .left
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .left: return "Left Option key"
        case .both: return "Both Option keys"
        case .neither: return "Neither"
        }
    }
}

struct MacKeyboardSettings: View {
    @AppStorage(OptionAsMeta.defaultsKey) private var choice = OptionAsMeta.left

    var body: some View {
        Section(header: Text("Keyboard")) {
            Picker("Use as Meta", selection: $choice) {
                ForEach(OptionAsMeta.allCases) { Text($0.title).tag($0) }
            }
            Text("Meta with a letter sends Escape and the letter, which shells and editors use for commands. An Option key that isn't Meta types accents and symbols.")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
    }
}

/// The page iOS shows in a sheet, for whichever tab is in front.
private struct MacSettingsView: View {
    @ObservedObject private var manager = TerminalTabManager.shared

    var body: some View {
        let tab = manager.selectedTab
        NavigationStack {
            TerminalSettingsView(appearanceSettings: tab.appearanceSettings, tabId: tab.id, showsDoneButton: false)
                .formStyle(.grouped)
        }
        .id(tab.id)
        .frame(minWidth: 440, idealWidth: 480, minHeight: 360, idealHeight: 620)
    }
}

/// A window of our own rather than a SwiftUI Settings scene: from macOS 14 only a SettingsLink
/// opens that, and the button in the terminal has to open it too.
@MainActor
enum MacSettingsWindow {
    private(set) static var window: NSWindow?

    static func show() {
        if window == nil {
            let made = NSWindow(contentViewController: NSHostingController(rootView: MacSettingsView()))
            made.title = "Settings"
            made.styleMask = [.titled, .closable, .resizable]
            made.isReleasedWhenClosed = false
            made.setContentSize(NSSize(width: 480, height: 620))
            made.center()
            made.setFrameAutosaveName("PSCALSettings")
            window = made
        }
        window?.makeKeyAndOrderFront(nil)
    }
}
