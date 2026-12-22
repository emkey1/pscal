// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// nextvi (vi) draws through the runtime's editor bridge rather than the terminal page. This
// shows its screen over the page, which keeps the keyboard.

import AppKit
import SwiftUI

/// iOS can give the editor a window of its own. The Mac keeps it in its terminal.
@MainActor
final class EditorWindowManager {
    nonisolated static let shared = EditorWindowManager()
    nonisolated static let externalWindowEnabled = false

    nonisolated private init() {}

    nonisolated var isVisible: Bool { false }
    nonisolated func refreshWindow() {}
}

final class EditorScreenView: NSView {
    private var text = NSAttributedString()
    private var cursor: TerminalCursorInfo?
    private var font = NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
    private var foreground = NSColor.white
    private var background = NSColor.black
    var onGeometryChange: ((Int, Int) -> Void)?

    override var isFlipped: Bool { true }

    /// Clicks and keys belong to the terminal underneath.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ snapshot: EditorSnapshot?, font: NSFont, foreground: NSColor, background: NSColor) {
        text = snapshot?.attributedText ?? NSAttributedString()
        cursor = snapshot?.cursor
        self.font = font
        self.foreground = foreground
        self.background = background
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        background.setFill()
        dirtyRect.fill()
        let cell = TerminalGeometryCalculator.characterMetrics(for: font)
        let lines = text.string.components(separatedBy: "\n")
        var offset = 0
        for (row, line) in lines.enumerated() {
            let length = line.utf16.count
            // By line, so that each sits on the grid whatever its font's own leading.
            text.attributedSubstring(from: NSRange(location: offset, length: length))
                .draw(at: NSPoint(x: 0, y: CGFloat(row) * cell.lineHeight))
            offset += length + 1
        }
        if let cursor {
            foreground.withAlphaComponent(0.5).setFill()
            NSRect(x: CGFloat(cursor.column) * cell.width, y: CGFloat(cursor.row) * cell.lineHeight,
                   width: cell.width, height: cell.lineHeight).fill(using: .sourceOver)
        }
    }
}

struct TerminalRendererView: NSViewRepresentable {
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

    func makeNSView(context: Context) -> EditorScreenView {
        let view = EditorScreenView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ nsView: EditorScreenView, context: Context) {
        nsView.show(isEditorMode ? editorSnapshot : nil, font: font,
                    foreground: foregroundColor, background: backgroundColor)
    }
}
