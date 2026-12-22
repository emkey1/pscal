import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import Darwin

// Forward declaration of C function
@_silgen_name("PSCALRuntimeApplyPathTruncation")
func PSCALRuntimeApplyPathTruncation(_ path: UnsafePointer<CChar>?)

// libc's environment is what each new tab copies, under a lock these take. On this side of the
// app they stand in for Darwin's, so no call site can miss it. Nothing here reaches a running tab.
@_silgen_name("vprocSetenvShim")
private func vprocSetenvShim(_ name: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>, _ overwrite: Int32) -> Int32
@_silgen_name("vprocUnsetenvShim")
private func vprocUnsetenvShim(_ name: UnsafePointer<CChar>) -> Int32

@discardableResult
func setenv(_ name: String, _ value: String, _ overwrite: Int32) -> Int32 {
    return vprocSetenvShim(name, value, overwrite)
}

@discardableResult
func unsetenv(_ name: String) -> Int32 {
    return vprocUnsetenvShim(name)
}

struct PathTruncationPreferences {
    static let enabledDefaultsKey = "com.pscal.terminal.pathTruncateEnabled"
    static let pathDefaultsKey = "com.pscal.terminal.pathTruncateValue"
}

final class PathTruncationManager {
    static let shared = PathTruncationManager()

    private init() { }

    func normalize(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return ""
        }

        let absolute = trimmed.hasPrefix("/") ? trimmed : "/" + trimmed
        let resolved = URL(fileURLWithPath: absolute).resolvingSymlinksInPath().path
        var normalized = resolved
        if normalized.isEmpty {
            return ""
        }
        if normalized == "/" {
            return normalized
        }

        while normalized.count > 1 && normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        return normalized
    }

    func defaultDocumentsPath() -> String {
        normalize(AppPaths.documents.path)
    }

    func apply(enabled: Bool, path: String) {
        if enabled {
            let normalized = normalize(path)
            if !normalized.isEmpty {
                withCStringPointer(normalized) { PSCALRuntimeApplyPathTruncation($0) }
                let tmpURL = URL(fileURLWithPath: normalized, isDirectory: true)
                    .appendingPathComponent("tmp", isDirectory: true)
                try? FileManager.default.createDirectory(at: tmpURL,
                                                         withIntermediateDirectories: true,
                                                         attributes: nil)
                return
            }
        }

        PSCALRuntimeApplyPathTruncation(nil)
    }

    func applyStoredPreference() {
        #if os(macOS)
        // Always on: see TerminalFontSettings.
        apply(enabled: true, path: normalize(defaultDocumentsPath()))
        #else
        let defaults = UserDefaults.standard
        let storedPath = defaults.string(
            forKey: PathTruncationPreferences.pathDefaultsKey
        )

        let normalizedPath: String
        if let storedPath, !storedPath.isEmpty {
            normalizedPath = normalize(storedPath)
        } else {
            normalizedPath = normalize(defaultDocumentsPath())
        }

        let enabled: Bool
        if defaults.object(forKey: PathTruncationPreferences.enabledDefaultsKey) != nil {
            enabled = defaults.bool(forKey: PathTruncationPreferences.enabledDefaultsKey)
        } else {
            enabled = false
        }

        apply(enabled: enabled, path: normalizedPath)
        #endif
    }
}
