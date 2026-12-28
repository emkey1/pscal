// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The names the shared files use for what UIKit and AppKit each have their own of.

import CoreLocation
import SwiftUI

#if canImport(UIKit)
import UIKit

typealias PlatformView = UIView
typealias PlatformColor = UIColor
typealias PlatformFont = UIFont

enum PlatformApp {
    /// Whether the web view is opaque. iOS makes it clear and colours the view behind it.
    static let pageDrawsBackground = false
    /// Room above a terminal's first line.
    static let terminalTopPadding: CGFloat = 32
    static let memoryWarningNotification: Notification.Name? = UIApplication.didReceiveMemoryWarningNotification
    static let contentSizeDidChange = UIContentSizeCategory.didChangeNotification

    static var screenScale: CGFloat { UIScreen.main.scale }

    @MainActor static func open(_ url: URL) {
        UIApplication.shared.open(url)
    }

    /// Asks over the window `view` is in, and does `action` if the answer is `button` and not Cancel.
    @MainActor static func ask(_ question: String, _ details: String, button: String, over view: UIView, action: @escaping @MainActor () -> Void) {
        guard var top = view.window?.rootViewController else { return }
        while let shown = top.presentedViewController, !shown.isBeingDismissed {
            top = shown
        }
        guard !(top is UIAlertController) else { return }
        let alert = UIAlertController(title: question, message: details, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: button, style: .default) { _ in action() })
        top.present(alert, animated: true)
    }

    /// Whatever has the keyboard gives it up.
    @MainActor static func resignKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    @MainActor static func announceSuccess(_ message: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    /// The size a terminal is worked out from when nothing else is known.
    static var fallbackWindowSize: CGSize {
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = scene.windows.first {
            return window.bounds.size
        }
        return UIScreen.main.bounds.size
    }
}

extension UIColor {
    func rgbComponents(in view: UIView) -> (red: CGFloat, green: CGFloat, blue: CGFloat)? {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard resolvedColor(with: view.traitCollection)
            .getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return (red, green, blue)
    }

    /// The same colour with nothing dynamic left in it, or nil if it has no RGB form.
    var asPlainRGB: UIColor? {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        guard getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

extension UIFont {
    /// What the terminal page is told to call this font.
    var pageFamilyName: String { familyName }

    func withTraits(_ traits: UIFontDescriptor.SymbolicTraits, size: CGFloat) -> UIFont? {
        fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: size) }
    }
}

#else
import AppKit

typealias PlatformView = NSView
typealias PlatformColor = NSColor
typealias PlatformFont = NSFont
// The shared files were written for iOS and say UIColor and UIFont throughout.
typealias UIColor = NSColor
typealias UIFont = NSFont
typealias UIFontDescriptor = NSFontDescriptor

enum PlatformApp {
    static let pageDrawsBackground = true
    static let terminalTopPadding: CGFloat = 4
    static let memoryWarningNotification: Notification.Name? = nil
    static let contentSizeDidChange = Notification.Name("com.pscal.platform.contentSizeDidChange")

    static var screenScale: CGFloat { NSScreen.main?.backingScaleFactor ?? 2 }

    @MainActor static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    /// Asks on the window `view` is in, and does `action` if the answer is `button` and not Cancel.
    @MainActor static func ask(_ question: String, _ details: String, button: String, over view: NSView, action: @escaping @MainActor () -> Void) {
        guard let window = view.window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = details
        // Not for the Return key: someone may be typing.
        alert.addButton(withTitle: button).keyEquivalent = ""
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: window) { answer in
            if answer == .alertFirstButtonReturn { action() }
        }
    }

    @MainActor static func resignKeyboard() {
        NSApp.keyWindow?.makeFirstResponder(nil)
    }

    @MainActor static func announceSuccess(_ message: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: message])
    }

    static var fallbackWindowSize: CGSize {
        NSApp.windows.first?.contentLayoutRect.size ?? CGSize(width: 800, height: 600)
    }
}

/// The iOS names of the system's colours, for the shared views.
extension NSColor {
    static var systemBackground: NSColor { .textBackgroundColor }
    static var secondarySystemBackground: NSColor { .windowBackgroundColor }
    static var label: NSColor { .labelColor }
    static var tertiaryLabel: NSColor { .tertiaryLabelColor }

    func rgbComponents(in view: NSView) -> (red: CGFloat, green: CGFloat, blue: CGFloat)? {
        var found: NSColor?
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            found = usingColorSpace(.sRGB)
        }
        guard let found else { return nil }
        return (found.redComponent, found.greenComponent, found.blueComponent)
    }

    var asPlainRGB: NSColor? {
        guard let rgb = usingColorSpace(.sRGB) else { return nil }
        return NSColor(srgbRed: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent,
                       alpha: rgb.alphaComponent)
    }
}

extension NSFontDescriptor.SymbolicTraits {
    static let traitBold = NSFontDescriptor.SymbolicTraits.bold
    static let traitItalic = NSFontDescriptor.SymbolicTraits.italic
}

extension NSFont {
    var pageFamilyName: String { familyName ?? "Menlo" }
    func withTraits(_ traits: NSFontDescriptor.SymbolicTraits, size: CGFloat) -> NSFont? {
        NSFont(descriptor: fontDescriptor.withSymbolicTraits(traits), size: size)
    }

    var lineHeight: CGFloat { ascender - descender + leading }
}
#endif

/// What people do to a control, and with what.
enum PlatformWords {
#if canImport(UIKit)
    static let tap = "Tap"
    static let hold = "Touch and hold"
    static let system = "iOS"
#else
    static let tap = "Click"
    static let hold = "Right-click"
    static let system = "macOS"
#endif
}

/// Where the app keeps its files. Never ask FileManager for Documents in shared code: in a Mac
/// app without the sandbox that is the user's own Documents folder.
enum AppPaths {
    /// Holds Documents. The bridge has the last word, so C and Swift can't differ.
    static let containerRoot = String(cString: PSCALPlatformContainerRoot())
    static let documents = URL(fileURLWithPath: containerRoot, isDirectory: true)
        .appendingPathComponent("Documents", isDirectory: true)
    static let applicationSupport = URL(fileURLWithPath: containerRoot, isDirectory: true)
        .appendingPathComponent("Library/Application Support", isDirectory: true)
}

extension CLAuthorizationStatus {
    /// macOS has one kind of permission, iOS a second for "while using the app".
    var allowsUpdates: Bool {
#if os(iOS)
        self == .authorizedAlways || self == .authorizedWhenInUse
#else
        self == .authorizedAlways
#endif
    }
}
