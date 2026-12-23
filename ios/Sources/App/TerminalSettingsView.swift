import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// A navigation view, unless the page is pushed onto one that already has a bar.
private struct SettingsNavigation<Content: View>: View {
    let pushed: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        if pushed {
            content()
        } else {
            NavigationView { content() }
        }
    }
}

struct TerminalSettingsView: View {
#if os(macOS)
    // Some versions of macOS give the window this title in place of its own.
    private static let title = "Settings"
#else
    private static let title = "Terminal Settings"
#endif

    @ObservedObject private var appearanceSettings: TerminalTabAppearanceSettings
    @ObservedObject private var tabManager = TerminalTabManager.shared
    @ObservedObject private var settings = TerminalFontSettings.shared
    @Environment(\.dismiss) private var dismiss
    private let tabId: UInt64
    private let showsDoneButton: Bool
    @State private var tabNameDraft: String
    @State private var resetTabNameOnAppStart: Bool
    @State private var startupCommandDraft: String
    @State private var copiedColors: Bool = false

    init(appearanceSettings: TerminalTabAppearanceSettings, tabId: UInt64, showsDoneButton: Bool = true) {
        _appearanceSettings = ObservedObject(wrappedValue: appearanceSettings)
        self.tabId = tabId
        self.showsDoneButton = showsDoneButton
        _tabNameDraft = State(initialValue: TerminalTabManager.shared.tabTitle(tabId: tabId) ?? "")
        _resetTabNameOnAppStart = State(initialValue: TerminalTabManager.shared.resetTabNameOnAppStart(tabId: tabId))
        _startupCommandDraft = State(initialValue: TerminalTabManager.shared.startupCommand(tabId: tabId) ?? "")
    }

    var body: some View {
        content
    }

    @ViewBuilder
    private var content: some View {
        SettingsNavigation(pushed: !showsDoneButton) {
            Form {
                Section(header: Text("Font")) {
                    Picker("Font",
                           selection: Binding(
                            get: { appearanceSettings.selectedFontID },
                            set: { appearanceSettings.updateFontSelection($0) }
                           )) {
                        ForEach(appearanceSettings.fontOptions) { option in
                            Text(option.displayName).tag(option.id)
                        }
                    }
                    .accessibilityHint("Select the font family for the terminal")

                    let previewFont = appearanceSettings.font(forPointSize: 16)
                    HStack {
                        Spacer()
                        Text("Sample AaBb123")
                            .font(Font(previewFont))
                            .foregroundColor(Color(appearanceSettings.foregroundColor))
                            .padding(.vertical, 8)
                            .padding(.horizontal, 16)
                            .background(Color(appearanceSettings.backgroundColor))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                            )
                        Spacer()
                    }
                    .padding(.vertical, 4)
                    .accessibilityLabel("Font preview with current settings")
                }

                Section(header: Text("Font Size")) {
                    Slider(
                        value: Binding(
                            get: { Double(appearanceSettings.pointSize) },
                            set: { appearanceSettings.updatePointSize(CGFloat($0)) }
                        ),
                        in: Double(appearanceSettings.minimumPointSize)...Double(appearanceSettings.maximumPointSize),
                        step: 1
                    )
                    .accessibilityLabel("Font Size")
                    .accessibilityValue("\(Int(appearanceSettings.pointSize)) points")
                    .accessibilityHint("Adjusts the size of the terminal font")

                    HStack {
                        Text("Current")
                        Spacer()
                        Text("\(Int(appearanceSettings.pointSize)) pt")
                            .font(.system(.body, design: .monospaced))
                    }
                    .accessibilityHidden(true)
                }

#if os(macOS)
                MacKeyboardSettings()
#endif

                Section(header: Text("Tab Name")) {
                    TextField(
                        "Tab name",
                        text: Binding(
                            get: { tabNameDraft },
                            set: { newValue in
                                _ = tabManager.updateTabTitle(tabId: tabId, rawTitle: newValue)
                                tabNameDraft = tabManager.tabTitle(tabId: tabId) ?? newValue
                            }
                        )
                    )
                    .plainTextEntry()
                    .accessibilityHint("Sets the custom name for this tab")

                    Toggle(
                        "Restore on app start",
                        isOn: Binding(
                            get: { resetTabNameOnAppStart },
                            set: { enabled in
                                _ = tabManager.updateResetTabNameOnAppStart(tabId: tabId, enabled: enabled)
                                resetTabNameOnAppStart = tabManager.resetTabNameOnAppStart(tabId: tabId)
                            }
                        )
                    )
                    .accessibilityHint("Applies the saved tab name when the app starts")

                    Text("Used for this tab profile. Enable restore to apply the saved name when the app starts.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                if !tabManager.isHostShell(tabId: tabId) {
                    Section(header: Text("Startup Command")) {
                        TextField(
                            "Run on tab startup",
                            text: Binding(
                                get: { startupCommandDraft },
                                set: { newValue in
                                    _ = tabManager.updateStartupCommand(tabId: tabId, rawCommand: newValue)
                                    startupCommandDraft = tabManager.startupCommand(tabId: tabId) ?? newValue
                                }
                            )
                        )
                        .plainTextEntry()
                        .accessibilityHint("Command to execute automatically when this tab launches")

                        Text("Runs once each time this tab profile launches. Leave empty to disable.")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("Colors")) {
                    ColorPicker(
                        "Background",
                        selection: Binding(
                            get: { Color(appearanceSettings.backgroundColor) },
                            set: { appearanceSettings.updateBackgroundColor(UIColor(swiftUIColor: $0)) }
                        )
                    )
                    .accessibilityHint("Select the background color for this tab")

                    ColorPicker(
                        "Foreground",
                        selection: Binding(
                            get: { Color(appearanceSettings.foregroundColor) },
                            set: { appearanceSettings.updateForegroundColor(UIColor(swiftUIColor: $0)) }
                        )
                    )
                    .accessibilityHint("Select the text color for this tab")

                    Button {
                        _ = tabManager.copyFirstTabColors(tabId: tabId)
                        withAnimation {
                            copiedColors = true
                        }
                        PlatformApp.announceSuccess("Copied first tab colors")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            withAnimation {
                                copiedColors = false
                            }
                        }
                    } label: {
                        HStack {
                            Text(copiedColors ? "Copied!" : "Copy First Tab Values")
                            if copiedColors {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                            }
                        }
                    }
                    .accessibilityLabel(copiedColors ? "Copied first tab colors" : "Copy first tab colors")
                    .accessibilityHint("Copies background and foreground colors from the first tab to the current tab")
                }

                #if os(iOS)
                Section(header: Text("Filesystem Paths")) {
                    Toggle(
                        "Present sandbox as /",
                        isOn: Binding(
                            get: { settings.pathTruncationEnabled },
                            set: { settings.updatePathTruncationEnabled($0) }
                        )
                    )
                    .accessibilityHint("Maps absolute paths to the truncation path. Requires restarting the app.")

                    Text("Requires restarting PSCAL to take effect.")
                        .font(.footnote)
                        .foregroundColor(.secondary)

                    TextField(
                        "PATH_TRUNCATE",
                        text: Binding(
                            get: { settings.pathTruncationPath },
                            set: { settings.updatePathTruncationPath($0) }
                        )
                    )
#if os(iOS)
                    .textInputAutocapitalization(.none)
#endif
                    .autocorrectionDisabled(true)
                    .font(.system(.body, design: .monospaced))
                    .disabled(!settings.pathTruncationEnabled)
                    .accessibilityHint("Enter the path to be used as the root for path truncation")

                    Button("Use Documents root") {
                        settings.useDocumentsPathForTruncation()
                    }
                    .disabled(!settings.pathTruncationEnabled)
                    .accessibilityHint("Resets the path truncation to the default Documents directory")

                    Text(
                        settings.pathTruncationEnabled
                        ? "Absolute paths map to \(settings.pathTruncationPath.isEmpty ? "Documents" : settings.pathTruncationPath)."
                        : "PATH_TRUNCATE is disabled; absolute paths reflect the full sandbox path."
                    )
                    .font(.footnote)
                    .foregroundColor(.secondary)

                    Text("Files app: PSCAL shows up under On My iPad; it exposes Documents/ (including home/).")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                #endif

                Section(header: Text("Devices")) {
                    Toggle(
                        "Enable /dev/location",
                        isOn: Binding(
                            get: { settings.locationDeviceEnabled },
                            set: { settings.updateLocationDeviceEnabled($0) }
                        )
                    )
                    .accessibilityHint("Exposes a live location feed to shell sessions")

                    Text("Expose a live location feed to shell sessions.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section(header: Text("Tabs at App Launch")) {
                    Picker("Tabs on launch", selection: Binding(
                        get: { settings.initialTabCount },
                        set: { settings.updateInitialTabCount($0) }
                    )) {
                        Text("One").tag(1)
                        Text("Two").tag(2)
                        Text("Three").tag(3)
                        Text("Four").tag(4)
                        Text("Five").tag(5)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityHint("Opens the chosen number of shell tabs when PSCAL starts.")

                    Text("Opens the chosen number of shell tabs when PSCAL starts.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section(header: Text("Init (Run Services)")) {
                    Toggle(
                        "Run init in first tab",
                        isOn: Binding(
                            get: { settings.runInitAsPid1OnFirstTab },
                            set: { settings.updateRunInitAsPid1OnFirstTab($0) }
                        )
                    )
                    .accessibilityHint("Starts the first tab with init in service mode. Requires restarting the app.")

                    Text("When enabled, PSCAL starts tab 1 with init --service-mode as the first process.")
                        .font(.footnote)
                        .foregroundColor(.secondary)

                    Text("Default is off. Restart PSCAL to apply.")
                        .font(.footnote)
                        .foregroundColor(.secondary)

                    Text("Init is non-interactive; open another tab for a shell prompt.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }

                Section {
                    VStack(spacing: 10) {
                        if let url = URL(string: "https://discord.gg/YWQVExN363") {
                            Link(destination: url) {
                                HStack {
                                    Text("Join the PSCAL Discord")
                                    Image(systemName: "arrow.up.right.square")
                                }
                            }
                            .accessibilityLabel("Join the P S C A L Discord server")
                        }

                        if let github = URL(string: "https://github.com/emkey1/smallclue") {
                            Link(destination: github) {
                                HStack {
                                    Text("Report bugs on GitHub")
                                    Image(systemName: "arrow.up.right.square")
                                }
                            }
                            .accessibilityLabel("Report bugs and suggestions on GitHub")
                        }
                    }
                    .font(.callout)
                    .frame(maxWidth: .infinity)
                    .foregroundColor(.blue)
                }

                Section(header: Text("About")) {
                    NavigationLink("Licences") {
                        LicencesView()
                    }
                    .accessibilityHint("Shows the licences of PSCAL and the software built into it")
                    // App Review wants the policy reachable from inside the app (5.1.1).
                    if let policy = URL(string: "https://emkey1.github.io/pscal/privacy/") {
                        Link("Privacy Policy", destination: policy)
                    }
                }
            }
            .navigationTitle(Self.title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if showsDoneButton {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }
        .applyDetents()
    }
}

// MARK: - Sheet Detents Helpers

@available(iOS 16.0, *)
private struct DetentModifier: ViewModifier {
    func body(content: Content) -> some View {
        content.presentationDetents([.medium, .large])
    }
}

private struct LegacyDetentModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
    }
}

private extension View {
    func applyDetents() -> some View {
        if #available(iOS 16.0, *) {
            return AnyView(self.modifier(DetentModifier()))
        } else {
            return AnyView(self.modifier(LegacyDetentModifier()))
        }
    }
}

private extension View {
    /// Names and commands are typed as they are, with no capitals or corrections added.
    func plainTextEntry() -> some View {
#if os(iOS)
        textInputAutocapitalization(.never).autocorrectionDisabled(true)
#else
        autocorrectionDisabled(true)
#endif
    }
}

#if canImport(UIKit)
extension UIColor {
    convenience init(swiftUIColor: Color) {
        if let cgColor = swiftUIColor.cgColor {
            self.init(cgColor: cgColor)
        } else {
            self.init(red: 1, green: 1, blue: 1, alpha: 1)
        }
    }
}
#else
extension NSColor {
    convenience init(swiftUIColor: Color) {
        self.init(swiftUIColor)
    }
}
#endif
