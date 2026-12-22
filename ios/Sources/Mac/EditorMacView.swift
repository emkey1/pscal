// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// nextvi (vi) writes to its terminal like any program, and the terminal page shows it. It also
// keeps a copy of its screen in the runtime's editor bridge, for a window of its own that iOS
// can be built with. The Mac app has no use for that copy.

import AppKit
import SwiftUI

@MainActor
final class EditorWindowManager {
    nonisolated static let shared = EditorWindowManager()
    nonisolated static let externalWindowEnabled = false

    nonisolated private init() {}

    nonisolated var isVisible: Bool { false }
    nonisolated func refreshWindow() {}
}

/// What TerminalView puts under the page while vi runs.
struct TerminalRendererView: View {
    let text: NSAttributedString
    let cursor: TerminalCursorInfo?
    let backgroundColor: NSColor
    let foregroundColor: NSColor
    let isEditorMode: Bool
    let isEditorWindowVisible: Bool
    let editorRenderToken: UInt64
    let font: NSFont
    let fontPointSize: CGFloat
    let editorSnapshot: EditorSnapshot?
    var onPaste: ((String) -> Void)? = nil
    var onInput: ((String) -> Void)? = nil
    let mouseMode: TerminalBuffer.MouseMode
    let mouseEncoding: TerminalBuffer.MouseEncoding
    var onGeometryChange: ((Int, Int) -> Void)? = nil

    var body: some View { Color.clear.allowsHitTesting(false) }
}
