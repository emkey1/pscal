// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// What a key on a Mac keyboard sends to a terminal, as xterm sends it.

import AppKit

enum TerminalKeyEncoder {
    enum Action: Equatable {
        case send(String)
        case interrupt
        case suspend
        /// Shift with Page Up, Page Down, Home or End looks back through the output, as in xterm.
        case scroll(HtermTerminalController.PageCommand)
        /// Text the input system should compose: accents, input methods, plain typing.
        case compose
    }

    static func action(for event: NSEvent, applicationCursor: Bool) -> Action {
        action(keyCode: event.keyCode,
               characters: event.characters ?? "",
               charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
               modifiers: event.modifierFlags,
               applicationCursor: applicationCursor,
               optionAsMeta: OptionAsMeta.current)
    }

    static func action(keyCode: UInt16,
                       characters: String,
                       charactersIgnoringModifiers bare: String,
                       modifiers: NSEvent.ModifierFlags,
                       applicationCursor: Bool,
                       optionAsMeta: OptionAsMeta = .left) -> Action {
        let shift = modifiers.contains(.shift)
        let control = modifiers.contains(.control)
        let option = modifiers.contains(.option)

        if shift, !control, !option, let command = scrollCommand(bare) {
            return .scroll(command)
        }
        if let special = specialKey(bare) {
            return .send(sequence(for: special, shift: shift, control: control, option: option,
                                  applicationCursor: applicationCursor))
        }

        switch keyCode {
        case 36, 76: // Return, Enter
            return .send(option ? "\u{1B}\r" : "\r")
        case 48: // Tab
            return .send(shift ? "\u{1B}[Z" : "\t")
        case 51: // Delete, which is backspace
            return .send(option ? "\u{1B}\u{7F}" : "\u{7F}")
        case 53: // Escape
            return .send("\u{1B}")
        default:
            break
        }

        if control, let scalar = bare.unicodeScalars.first, let code = controlCode(for: scalar) {
            // These two go through the runtime's own path, as they do on iOS.
            if !option {
                if code.value == 0x03 { return .interrupt }
                if code.value == 0x1A { return .suspend }
            }
            return .send((option ? "\u{1B}" : "") + String(code))
        }

        // The left Option key is Meta, as on iPad, unless the user has chosen otherwise. The right
        // one still types what the layout has on it, which on many keyboards includes @, [ and |.
        if option, optionAsMeta == .both || (optionAsMeta == .left && isLeftOption(modifiers)), let scalar = bare.unicodeScalars.first,
           scalar.isASCII, scalar.value >= 0x20, scalar.value != 0x7F {
            return .send("\u{1B}" + String(scalar))
        }
        return .compose
    }

    private static func scrollCommand(_ bare: String) -> HtermTerminalController.PageCommand? {
        switch bare.unicodeScalars.first.map({ Int($0.value) }) {
        case NSPageUpFunctionKey: return .pageUp
        case NSPageDownFunctionKey: return .pageDown
        case NSHomeFunctionKey: return .scrollToTop
        case NSEndFunctionKey: return .scrollToBottom
        default: return nil
        }
    }

    private static func isLeftOption(_ modifiers: NSEvent.ModifierFlags) -> Bool {
        let left = UInt(NX_DEVICELALTKEYMASK)
        let right = UInt(NX_DEVICERALTKEYMASK)
        // An event made by software may name neither side, and is taken for the left one.
        return modifiers.rawValue & left != 0 || modifiers.rawValue & right == 0
    }

    private static func controlCode(for scalar: UnicodeScalar) -> UnicodeScalar? {
        switch scalar {
        case " ", "2": return "\u{00}"
        case "/": return "\u{1F}"
        case "?": return "\u{7F}"
        case "6": return "\u{1E}"
        default:
            // A keyboard may already report the control code itself.
            if scalar.value < 0x20 { return scalar }
            guard scalar.value >= 0x40, scalar.value < 0x7F else { return nil }
            return UnicodeScalar(scalar.value & 0x1F)
        }
    }

    private enum SpecialKey {
        /// Ends in a letter: arrows, Home, End.
        case letter(Character)
        /// F1 to F4, which are SS3 without a modifier.
        case function(Character)
        /// `ESC [ n ~`.
        case tilde(Int)
    }

    private static func specialKey(_ bare: String) -> SpecialKey? {
        guard let value = bare.unicodeScalars.first?.value, value >= 0xF700 else { return nil }
        switch Int(value) {
        case NSUpArrowFunctionKey: return .letter("A")
        case NSDownArrowFunctionKey: return .letter("B")
        case NSRightArrowFunctionKey: return .letter("C")
        case NSLeftArrowFunctionKey: return .letter("D")
        case NSHomeFunctionKey: return .letter("H")
        case NSEndFunctionKey: return .letter("F")
        case NSInsertFunctionKey, NSHelpFunctionKey: return .tilde(2)
        case NSDeleteFunctionKey: return .tilde(3)
        case NSPageUpFunctionKey: return .tilde(5)
        case NSPageDownFunctionKey: return .tilde(6)
        case NSF1FunctionKey: return .function("P")
        case NSF2FunctionKey: return .function("Q")
        case NSF3FunctionKey: return .function("R")
        case NSF4FunctionKey: return .function("S")
        case NSF5FunctionKey: return .tilde(15)
        case NSF6FunctionKey: return .tilde(17)
        case NSF7FunctionKey: return .tilde(18)
        case NSF8FunctionKey: return .tilde(19)
        case NSF9FunctionKey: return .tilde(20)
        case NSF10FunctionKey: return .tilde(21)
        case NSF11FunctionKey: return .tilde(23)
        case NSF12FunctionKey: return .tilde(24)
        default: return nil
        }
    }

    private static func sequence(for key: SpecialKey, shift: Bool, control: Bool, option: Bool,
                                 applicationCursor: Bool) -> String {
        let modifier = 1 + (shift ? 1 : 0) + (option ? 2 : 0) + (control ? 4 : 0)
        switch key {
        case .letter(let final):
            if modifier > 1 { return "\u{1B}[1;\(modifier)\(final)" }
            return (applicationCursor ? "\u{1B}O" : "\u{1B}[") + String(final)
        case .function(let final):
            return modifier > 1 ? "\u{1B}[1;\(modifier)\(final)" : "\u{1B}O\(final)"
        case .tilde(let number):
            return modifier > 1 ? "\u{1B}[\(number);\(modifier)~" : "\u{1B}[\(number)~"
        }
    }
}
