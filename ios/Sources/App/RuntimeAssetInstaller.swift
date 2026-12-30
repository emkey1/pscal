import Foundation
import Darwin
import CryptoKit

private enum RuntimePaths {
    static var documentsDirectory: URL {
        AppPaths.documents
    }

    static var runtimeRootDirectory: URL {
        documentsDirectory
    }

    static var examplesWorkspaceDirectory: URL {
        homeDirectory.appendingPathComponent("Examples", isDirectory: true)
    }

    static var docsWorkspaceDirectory: URL {
        homeDirectory.appendingPathComponent("Docs", isDirectory: true)
    }

    static var workspaceExamplesVersionMarker: URL {
        homeDirectory.appendingPathComponent(".examples.version", isDirectory: false)
    }

    static var workspaceExamplesRecord: URL {
        homeDirectory.appendingPathComponent(".examples.shipped", isDirectory: false)
    }

    static var workspaceExamplesModesMarker: URL {
        homeDirectory.appendingPathComponent(".examples.modes", isDirectory: false)
    }

    static var workspaceDocsVersionMarker: URL {
        homeDirectory.appendingPathComponent(".docs.version", isDirectory: false)
    }

    static var workspaceDocsRecord: URL {
        homeDirectory.appendingPathComponent(".docs.shipped", isDirectory: false)
    }

    static var tmpDirectory: URL {
        documentsDirectory.appendingPathComponent("tmp", isDirectory: true)
    }

    static var homeDirectory: URL {
        documentsDirectory.appendingPathComponent("home", isDirectory: true)
    }

    static var workspaceEtcDirectory: URL {
        documentsDirectory.appendingPathComponent("etc", isDirectory: true)
    }

    static var workspaceEtcVersionMarker: URL {
        documentsDirectory.appendingPathComponent(".etc.version", isDirectory: false)
    }

    static var workspaceEtcRecord: URL {
        documentsDirectory.appendingPathComponent(".etc.shipped", isDirectory: false)
    }

    // Workspace root == documentsDirectory; keep bin/src there (not under home/)
    static var workspaceBinDirectory: URL {
        documentsDirectory.appendingPathComponent("bin", isDirectory: true)
    }

    static var workspaceBinVersionMarker: URL {
        documentsDirectory.appendingPathComponent(".bin.version", isDirectory: false)
    }

    static var workspaceSrcCompilerDirectory: URL {
        documentsDirectory.appendingPathComponent("src/compiler", isDirectory: true)
    }

    static var workspaceSrcCoreDirectory: URL {
        documentsDirectory.appendingPathComponent("src/core", isDirectory: true)
    }

    static var workspaceFontsDirectory: URL {
        documentsDirectory.appendingPathComponent("fonts", isDirectory: true)
    }

    static var workspaceLibSoundsDirectory: URL {
        documentsDirectory.appendingPathComponent("lib/sounds", isDirectory: true)
    }

    static var legacySysfilesDirectory: URL {
        documentsDirectory.appendingPathComponent("sysfiles", isDirectory: true)
    }

    static var sandboxVarHtdocsDirectory: URL {
        documentsDirectory.appendingPathComponent("var/htdocs", isDirectory: true)
    }

    static var sandboxVarLogDirectory: URL {
        documentsDirectory.appendingPathComponent("var/log", isDirectory: true)
    }
}

final class RuntimeAssetInstaller {
    static let shared = RuntimeAssetInstaller()

    private let fileManager = FileManager.default
    private let workspaceInstallLock = NSLock()
    private var skelHomeInstalled: Bool = false
    private let skelInstallLock = NSLock()
    private let assetsVersion: String = {
        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, !build.isEmpty {
            return build
        }
        if let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, !short.isEmpty {
            return short
        }
        return "0"
    }()

    private init() {}

    func prepareWorkspace() {
        workspaceInstallLock.lock()
        defer { workspaceInstallLock.unlock() }

        guard let bundleRoot = Bundle.main.resourceURL else {
            NSLog("PSCAL iOS: missing bundle resource root; cannot configure runtime paths.")
            return
        }

        migrateLegacySysfilesIfNeeded()

        do {
            try ensureWorkspaceDirectoriesExist()
        } catch {
            NSLog("PSCAL iOS: failed to initialize workspace directories: %@", error.localizedDescription)
        }

        installWorkspaceExamplesIfNeeded(bundleRoot: bundleRoot)
        installWorkspaceDocsIfNeeded(bundleRoot: bundleRoot)
        installWorkspaceEtcIfNeeded(bundleRoot: bundleRoot)
        installWorkspaceBinIfNeeded(bundleRoot: bundleRoot)
        installWorkspaceSrcIfNeeded(bundleRoot: bundleRoot)
        installWorkspaceFontsIfNeeded(bundleRoot: bundleRoot)
        installWorkspaceSoundAssetsIfNeeded(bundleRoot: bundleRoot)
        stageSimpleWebServerAssets(bundleRoot: bundleRoot)
        configureRuntimeEnvironment(bundleRoot: bundleRoot)

        let workspacePath = RuntimePaths.documentsDirectory.path
        renewLinksIfMoved(workspacePath)
        if !fileManager.changeCurrentDirectoryPath(workspacePath) {
            NSLog("PSCAL iOS: failed to switch working directory to %@", workspacePath)
        }
        setenv("PSCALI_WORKSPACE_ROOT", workspacePath, 1)

        // Only seed the skeleton home once per app launch; subsequent tabs
        // should respect user edits/removals of ~/.exshrc and other dotfiles.
        var shouldInstallSkel = false
        skelInstallLock.lock()
        if !skelHomeInstalled {
            skelHomeInstalled = true
            shouldInstallSkel = true
        }
        skelInstallLock.unlock()
        if shouldInstallSkel {
            installSkelHomeIfNeeded()
        }
    }

    /// An absolute symbolic link is stored with the device's own path, which has a new number in it after an update,
    /// a restore or a move to another device.
    private func renewLinksIfMoved(_ documents: String) {
        let key = "com.pscal.linksRenewedFor"
        guard getenv("PATH_TRUNCATE") != nil, UserDefaults.standard.string(forKey: key) != documents else { return }
        let renewed = pscalRuntimeRenewLinks()
        UserDefaults.standard.set(documents, forKey: key)
        NSLog("PSCAL iOS: %d symbolic links lead into %@ again", renewed, documents)
    }

    private func installWorkspaceExamplesIfNeeded(bundleRoot: URL) {
        let bundledExamples = bundleRoot.appendingPathComponent("Examples", isDirectory: true)
        guard fileManager.fileExists(atPath: bundledExamples.path) else {
            NSLog("PSCAL iOS: bundle missing Examples directory; skipping copy.")
            return
        }

        let workspaceExamples = RuntimePaths.examplesWorkspaceDirectory
        if needsWorkspaceExamplesRefresh(installRoot: bundleRoot.path) {
            do {
                if isSymbolicLink(at: workspaceExamples) {
                    try fileManager.removeItem(at: workspaceExamples)
                }
                try ensureWorkspaceDirectoriesExist()
                try mergeShipped(from: bundledExamples, into: workspaceExamples,
                                 record: RuntimePaths.workspaceExamplesRecord,
                                 marker: RuntimePaths.workspaceExamplesVersionMarker,
                                 installRoot: bundleRoot.path, removesDropped: true) { _, file in
                    self.isUnchanged(file, since: RuntimePaths.workspaceExamplesVersionMarker)
                }
                try writeWorkspaceExamplesVersionMarker()
                restoreExampleExecuteBits(in: workspaceExamples)
                NSLog("PSCAL iOS: refreshed Examples workspace at %@", workspaceExamples.path)
            } catch {
                NSLog("PSCAL iOS: failed to install workspace Examples directory: %@", error.localizedDescription)
            }
        } else {
            var copiedCount = 0
            do {
                copiedCount = try copyMissingItemsWithCount(from: bundledExamples, to: workspaceExamples)
                if copiedCount > 0 {
                    rewritePlaceholders(in: workspaceExamples, installRoot: bundleRoot.path)
                    NSLog("PSCAL iOS: ensured Examples workspace at %@ (installed %d missing file(s))",
                          workspaceExamples.path, copiedCount)
                }
            } catch {
                NSLog("PSCAL iOS: failed to sync missing Examples files at %@: %@",
                      workspaceExamples.path, error.localizedDescription)
            }
            // Once for a tree copied by a build that left the bits off, and again whenever
            // files arrive; not every launch, so a bit the user cleared stays cleared.
            if copiedCount > 0 || !fileManager.fileExists(atPath: RuntimePaths.workspaceExamplesModesMarker.path) {
                restoreExampleExecuteBits(in: workspaceExamples)
            }
        }
    }

    /// Installing an app clears the execute bit on every bundled file that isn't a binary,
    /// so the examples arrive as plain documents: File Manager opens one in a viewer rather
    /// than running it. A file that starts with `#!` is a program, and gets the bit back.
    private func restoreExampleExecuteBits(in directory: URL) {
        guard let enumerator = fileManager.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            return
        }
        var restored = 0
        for case let fileURL as URL in enumerator {
            guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else {
                continue
            }
            var info = stat()
            guard stat(fileURL.path, &info) == 0, info.st_mode & 0o111 == 0 else {
                continue
            }
            guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
                continue
            }
            let start = (try? handle.read(upToCount: 2)) ?? nil
            try? handle.close()
            guard start == Data([0x23, 0x21]) else {
                continue
            }
            if chmod(fileURL.path, (info.st_mode & 0o7777) | 0o111) == 0 {
                restored += 1
            }
        }
        if restored > 0 {
            NSLog("PSCAL iOS: marked %d example program(s) executable", restored)
        }
        try? Data("1\n".utf8).write(to: RuntimePaths.workspaceExamplesModesMarker, options: [.atomic])
    }

    private func installWorkspaceDocsIfNeeded(bundleRoot: URL) {
        let bundledDocs = bundleRoot.appendingPathComponent("Docs", isDirectory: true)
        guard fileManager.fileExists(atPath: bundledDocs.path) else {
            NSLog("PSCAL iOS: bundle missing Docs directory; skipping copy.")
            return
        }

        let workspaceDocs = RuntimePaths.docsWorkspaceDirectory
        if needsWorkspaceDocsRefresh() {
            do {
                if isSymbolicLink(at: workspaceDocs) {
                    try fileManager.removeItem(at: workspaceDocs)
                }
                try ensureWorkspaceDirectoriesExist()
                try mergeShipped(from: bundledDocs, into: workspaceDocs,
                                 record: RuntimePaths.workspaceDocsRecord,
                                 marker: RuntimePaths.workspaceDocsVersionMarker,
                                 installRoot: bundleRoot.path, removesDropped: true) { _, file in
                    self.isUnchanged(file, since: RuntimePaths.workspaceDocsVersionMarker)
                }
                try writeWorkspaceDocsVersionMarker()
                NSLog("PSCAL iOS: refreshed Docs workspace at %@", workspaceDocs.path)
            } catch {
                NSLog("PSCAL iOS: failed to install Docs directory: %@", error.localizedDescription)
            }
        }

        ensureLicensesFromBundle(bundleRoot: bundleRoot, workspaceDocs: workspaceDocs)
    }

    private func ensureLicensesFromBundle(bundleRoot: URL, workspaceDocs: URL) {
        let bundledLicenses = bundleRoot.appendingPathComponent("Docs/Licenses", isDirectory: true)
        let destLicenses = workspaceDocs.appendingPathComponent("Licenses", isDirectory: true)
        var sources: [URL] = []
        if fileManager.fileExists(atPath: bundledLicenses.path) {
            sources.append(contentsOf: (try? fileManager.contentsOfDirectory(at: bundledLicenses, includingPropertiesForKeys: nil)) ?? [])
        }
        if sources.isEmpty {
            // Fallback: look for flat license files in the bundle root.
            let fallbackNames = ["pscal_LICENSE.txt", "openssl_LICENSE.txt", "curl_LICENSE.txt", "sdl_LICENSE.txt", "nextvi_LICENSE.txt", "micro_LICENSE.txt", "openssh_LICENSE.txt", "libgit2_LICENSE.txt", "yyjson_LICENSE.txt", "hterm_LICENSE.txt"]
            for name in fallbackNames {
                let candidate = bundleRoot.appendingPathComponent(name)
                if fileManager.fileExists(atPath: candidate.path) {
                    sources.append(candidate)
                }
            }
            if sources.isEmpty {
                // Last resort: create the directory so the help command has a place to look, but avoid noisy logs.
                try? fileManager.createDirectory(at: destLicenses, withIntermediateDirectories: true)
                return
            }
        }
        do {
            if !fileManager.fileExists(atPath: destLicenses.path) || isSymbolicLink(at: destLicenses) {
                try fileManager.createDirectory(at: destLicenses, withIntermediateDirectories: true)
            }
            for src in sources {
                let dst = destLicenses.appendingPathComponent(src.lastPathComponent)
                if !fileManager.fileExists(atPath: dst.path) {
                    try fileManager.copyItem(at: src, to: dst)
                }
            }
        } catch {
            NSLog("PSCAL iOS: failed to install license files: %@", error.localizedDescription)
        }
    }

    private func installWorkspaceEtcIfNeeded(bundleRoot: URL) {
        let bundledEtc = bundleRoot.appendingPathComponent("etc", isDirectory: true)
        guard fileManager.fileExists(atPath: bundledEtc.path) else {
            NSLog("PSCAL iOS: bundle missing etc directory; skipping installation.")
            return
        }

        let workspaceEtc = RuntimePaths.workspaceEtcDirectory
        if needsWorkspaceEtcRefresh() {
            do {
                if isSymbolicLink(at: workspaceEtc) {
                    try fileManager.removeItem(at: workspaceEtc)
                }
                try ensureWorkspaceDirectoriesExist()
                // Those people edit. With no record, one of these that differs is theirs.
                let userEdited: Set<String> = ["hosts", "passwd", "group", "fstab", "shadow", "sudoers", "hostname",
                                               "rc.local", "profile", "exshrc"]
                try mergeShipped(from: bundledEtc, into: workspaceEtc,
                                 record: RuntimePaths.workspaceEtcRecord,
                                 marker: RuntimePaths.workspaceEtcVersionMarker,
                                 installRoot: bundleRoot.path, removesDropped: false) { path, _ in
                    !userEdited.contains(path)
                }
                try writeWorkspaceEtcVersionMarker()
                NSLog("PSCAL iOS: installed etc assets to %@", workspaceEtc.path)
            } catch {
                NSLog("PSCAL iOS: failed to install etc assets: %@", error.localizedDescription)
            }
        }

        ensureEtcFileNamed("passwd", bundleRoot: bundleRoot)
        ensureEtcFileNamed("shadow", bundleRoot: bundleRoot, permissions: 0o640)
        ensureEtcFileNamed("sudoers", bundleRoot: bundleRoot, permissions: 0o640)
        ensureRootHome(bundleRoot: bundleRoot)
        ensureEtcFileNamed("group", bundleRoot: bundleRoot)
        ensureEtcFileNamed("hosts", bundleRoot: bundleRoot)
        ensureEtcFileNamed("fstab", bundleRoot: bundleRoot)
        // Ensure word lists are always present even if workspace/etc already exists.
        ensureEtcFileNamed("words", bundleRoot: bundleRoot)
        ensureEtcFileNamed("words.short", bundleRoot: bundleRoot)
        ensureEtcFileNamed("words.many", bundleRoot: bundleRoot)
        ensureEtcFileNamed("rc",
                           bundleRoot: bundleRoot,
                           executable: true,
                           replaceExisting: true,
                           replaceExistingIfDifferent: true)
        installWorkspaceRcScript()
        ensureEtcSubdirectoryNamed("ssh", bundleRoot: bundleRoot)
        ensureWorkspaceEtcSubdirectoryNamed("service")
    }

    private func installWorkspaceBinIfNeeded(bundleRoot: URL) {
        let bundledBin = bundleRoot.appendingPathComponent("bin", isDirectory: true)
        let workspaceBin = RuntimePaths.workspaceBinDirectory
        do {
            let refreshNeeded = needsWorkspaceBinRefresh()
            try ensureDocumentsDirectoryExists()
            migrateLegacyBinIfNeeded()
            try fileManager.createDirectory(at: workspaceBin, withIntermediateDirectories: true)

            var copiedCount = 0
            var bundledIsDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: bundledBin.path, isDirectory: &bundledIsDirectory),
               bundledIsDirectory.boolValue {
                // The Tiny compiler belongs to the app, not the user, so keep
                // it identical to the bundle: an update must replace a stale
                // copy, not just fill in a missing one. bin/tiny runs tiny.pbc
                // in preference to tiny.clike, so a tiny.pbc the bundle does
                // not ship is left over from an older release and has to go.
                for name in ["tiny", "tiny.clike", "tiny.pbc"] {
                    let bundled = bundledBin.appendingPathComponent(name, isDirectory: false)
                    let installed = workspaceBin.appendingPathComponent(name, isDirectory: false)
                    if fileManager.fileExists(atPath: bundled.path) {
                        if try replaceIfChanged(installed, with: bundled) {
                            copiedCount += 1
                        }
                    } else if fileManager.fileExists(atPath: installed.path) || isSymbolicLink(at: installed) {
                        try fileManager.removeItem(at: installed)
                        NSLog("PSCAL iOS: removed stale %@", installed.path)
                    }
                }
                copiedCount += try copyMissingItemsWithCount(from: bundledBin, to: workspaceBin)
            } else {
                NSLog("PSCAL iOS: bundle missing bin directory; preserving existing workspace bin at %@", workspaceBin.path)
            }

            let tinyWrapper = workspaceBin.appendingPathComponent("tiny", isDirectory: false)
            if fileManager.fileExists(atPath: tinyWrapper.path) {
                try markExecutable(at: tinyWrapper)
            } else {
                NSLog("PSCAL iOS: tiny wrapper not found after install at %@", tinyWrapper.path)
            }
            try writeWorkspaceBinVersionMarker()
            if copiedCount > 0 || refreshNeeded {
                NSLog("PSCAL iOS: ensured bin assets at %@ (wrote %d file(s))",
                      workspaceBin.path,
                      copiedCount)
            }
        } catch {
            NSLog("PSCAL iOS: failed to install bin assets: %@", error.localizedDescription)
        }
    }

    // tiny.clike reads opcodes.def, version.h and var_type.h from
    // $PSCALI_WORKSPACE_ROOT/src when it compiles, and they must describe the
    // VM this build runs. Mirror both directories from the bundle on every
    // launch rather than only when the build number changes: a development
    // build that keeps its number can still change the VM.
    private func installWorkspaceSrcIfNeeded(bundleRoot: URL) {
        migrateLegacySrcIfNeeded()
        let directories = [
            (bundleRoot.appendingPathComponent("src/compiler", isDirectory: true),
             RuntimePaths.workspaceSrcCompilerDirectory),
            (bundleRoot.appendingPathComponent("src/core", isDirectory: true),
             RuntimePaths.workspaceSrcCoreDirectory)
        ]
        for (bundled, workspace) in directories {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: bundled.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                NSLog("PSCAL iOS: bundle missing %@; tiny cannot compile", bundled.path)
                continue
            }
            do {
                let copiedCount = try mirrorFiles(from: bundled, to: workspace)
                if copiedCount > 0 {
                    NSLog("PSCAL iOS: installed %d tiny header file(s) into %@", copiedCount, workspace.path)
                }
            } catch {
                NSLog("PSCAL iOS: failed to install tiny headers into %@: %@",
                      workspace.path, error.localizedDescription)
            }
        }
    }

    private func installWorkspaceFontsIfNeeded(bundleRoot: URL) {
        let bundledFonts = bundleRoot.appendingPathComponent("fonts", isDirectory: true)
        guard fileManager.fileExists(atPath: bundledFonts.path) else { return }
        let workspaceFonts = RuntimePaths.workspaceFontsDirectory
        do {
            try fileManager.createDirectory(at: workspaceFonts, withIntermediateDirectories: true)
            let copiedCount = try copyMissingItemsWithCount(from: bundledFonts, to: workspaceFonts)
            if copiedCount > 0 {
                NSLog("PSCAL iOS: ensured fonts assets at %@ (installed %d missing file(s))",
                      workspaceFonts.path, copiedCount)
            }
        } catch {
            NSLog("PSCAL iOS: failed to stage fonts assets into workspace (%@): %@",
                  workspaceFonts.path, error.localizedDescription)
        }
    }

    private func installWorkspaceSoundAssetsIfNeeded(bundleRoot: URL) {
        let bundledSounds = bundleRoot.appendingPathComponent("lib/sounds", isDirectory: true)
        guard fileManager.fileExists(atPath: bundledSounds.path) else {
            NSLog("PSCAL iOS: bundle missing lib/sounds directory; skipping sound staging.")
            return
        }

        let targets: [URL] = [
            RuntimePaths.workspaceLibSoundsDirectory,
            RuntimePaths.homeDirectory.appendingPathComponent("lib/sounds", isDirectory: true)
        ]

        for target in targets {
            do {
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                let copiedCount = try copyMissingItemsWithCount(from: bundledSounds, to: target)
                if copiedCount > 0 {
                    NSLog("PSCAL iOS: ensured sound assets at %@ (installed %d missing file(s))",
                          target.path, copiedCount)
                }
            } catch {
                NSLog("PSCAL iOS: failed to stage sound assets into %@: %@",
                      target.path, error.localizedDescription)
            }
        }
    }

    private func needsWorkspaceExamplesRefresh(installRoot: String) -> Bool {
        let workspaceExamples = RuntimePaths.examplesWorkspaceDirectory
        let record = shippedRecord(RuntimePaths.workspaceExamplesRecord, marker: RuntimePaths.workspaceExamplesVersionMarker)
        if record?[recordedRoot] != installRoot {
            return true  // no record yet, or the app is in another folder than the examples name
        }
        var isDirectory: ObjCBool = false
        let exists = fileManager.fileExists(atPath: workspaceExamples.path, isDirectory: &isDirectory)
        if !exists {
            return true
        }
        if isSymbolicLink(at: workspaceExamples) {
            return true
        }
        if !isDirectory.boolValue {
            return true
        }
        if directoryIsEmpty(workspaceExamples) {
            return true
        }
        if missingCriticalExamples(at: workspaceExamples) {
            return true
        }
        guard let data = try? Data(contentsOf: RuntimePaths.workspaceExamplesVersionMarker),
              let recorded = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !recorded.isEmpty else {
            return true
        }
        return recorded != assetsVersion
    }

    private func missingCriticalExamples(at root: URL) -> Bool {
        // At minimum we expect the simple_web_server example to be present.
        let clikeServer = root.appendingPathComponent("clike/base/simple_web_server", isDirectory: false)
        return !fileManager.fileExists(atPath: clikeServer.path)
    }

    private func needsWorkspaceBinRefresh() -> Bool {
        let binDir = RuntimePaths.workspaceBinDirectory
        var isDirectory: ObjCBool = false
        if !fileManager.fileExists(atPath: binDir.path, isDirectory: &isDirectory) || !isDirectory.boolValue {
            return true
        }
        let tiny = binDir.appendingPathComponent("tiny")
        if !fileManager.isExecutableFile(atPath: tiny.path) {
            return true
        }
        let tinySource = binDir.appendingPathComponent("tiny.clike")
        guard fileManager.fileExists(atPath: tinySource.path) else {
            return true
        }
        guard let data = try? Data(contentsOf: RuntimePaths.workspaceBinVersionMarker),
              let recorded = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !recorded.isEmpty else {
            return true
        }
        return recorded != assetsVersion
    }

    private func ensureEtcSubdirectoryNamed(_ name: String, bundleRoot: URL) {
        let bundledEtc = bundleRoot.appendingPathComponent("etc", isDirectory: true)
        let bundleSubdirectory = bundledEtc.appendingPathComponent(name, isDirectory: true)
        guard fileManager.fileExists(atPath: bundleSubdirectory.path) else {
            return
        }
        let workspaceSubdirectory = RuntimePaths.workspaceEtcDirectory.appendingPathComponent(name, isDirectory: true)
        do {
            try ensureWorkspaceDirectoriesExist()
            var isDirectory: ObjCBool = false
            let exists = fileManager.fileExists(atPath: workspaceSubdirectory.path, isDirectory: &isDirectory)
            if !exists || !isDirectory.boolValue {
                if exists {
                    try fileManager.removeItem(at: workspaceSubdirectory)
                }
                try fileManager.createDirectory(at: workspaceSubdirectory, withIntermediateDirectories: true)
            }
            try copyMissingItems(from: bundleSubdirectory, to: workspaceSubdirectory)
        } catch {
            NSLog("PSCAL iOS: failed to sync etc/%@ assets: %@", name, error.localizedDescription)
        }
    }

    // In a record of what was shipped, beside the files: the build that put them there, and the
    // app's folder then. No file's path in it starts with a slash.
    private let recordedBuild = "/build"
    private let recordedRoot = "/root"

    /// The app's folder, as a file it ships names it until that is installed. An update changes it.
    private let installRootTokens = ["@PSCAL_INSTALL_ROOT_RESOLVED@", "@PSCAL_INSTALL_ROOT@"]

    /// Puts a new build's files in a folder its owner uses too, and loses nothing of theirs. The
    /// SHA-256 of each file the app ships is recorded. A file still as shipped takes the new
    /// build's copy, or goes if the build dropped it. A missing one is copied. One that differs
    /// from what was shipped is the owner's and stays, as does any the app never had. With no
    /// record (the first update that keeps one), `isAsShipped` speaks for a file that differs.
    private func mergeShipped(from bundled: URL,
                              into folder: URL,
                              record recordURL: URL,
                              marker: URL,
                              installRoot: String,
                              removesDropped: Bool,
                              isAsShipped: (_ path: String, _ file: URL) -> Bool) throws {
        let previous = shippedRecord(recordURL, marker: marker)
        let previousRoot = previous?[recordedRoot]
        // Whichever folder of the app a file names, it is the same file.
        let roots = (installRootTokens + [installRoot, previousRoot ?? ""]).filter { !$0.isEmpty }.map { Data($0.utf8) }
        func hash(_ contents: Data) -> String {
            var contents = contents
            for root in roots {
                while let found = contents.range(of: root) {
                    contents.removeSubrange(found)
                }
            }
            return sha256Hex(contents)
        }
        func kind(_ url: URL) -> FileAttributeType? {
            (try? fileManager.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
        }

        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let walker = fileManager.enumerator(atPath: bundled.path) else {
            return
        }
        var shipped: [String: String] = [:]
        var failure: Error?
        for case let path as String in walker where (path as NSString).lastPathComponent != ".DS_Store" {
            let source = bundled.appendingPathComponent(path)
            let target = folder.appendingPathComponent(path)
            let there = kind(target)
            do {
                if kind(source) == .typeDirectory {
                    if there == nil {
                        try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                    } else if there != .typeDirectory {
                        walker.skipDescendants()  // the owner has something else by that name
                    }
                    continue
                }
                let bundledHash = hash(try Data(contentsOf: source))
                shipped[path] = bundledHash
                if there != nil {
                    guard there == .typeRegular, let current = try? Data(contentsOf: target) else {
                        continue
                    }
                    let currentHash = hash(current)
                    if currentHash == bundledHash {
                        continue
                    }
                    guard previous.map({ $0[path] == currentHash }) ?? isAsShipped(path, target) else {
                        NSLog("PSCAL iOS: keeping the owner's %@/%@", folder.lastPathComponent, path)
                        continue
                    }
                    try fileManager.removeItem(at: target)
                }
                try fileManager.copyItem(at: source, to: target)
            } catch {
                NSLog("PSCAL iOS: failed to install %@/%@: %@", folder.lastPathComponent, path, error.localizedDescription)
                failure = error  // The rest still go in. With no version marker, the next launch tries again.
            }
        }
        if removesDropped && failure == nil && !shipped.isEmpty {
            for (path, old) in previous ?? [:] where shipped[path] == nil && !path.hasPrefix("/") {
                let target = folder.appendingPathComponent(path)
                guard kind(target) == .typeRegular, let current = try? Data(contentsOf: target), hash(current) == old else {
                    continue
                }
                try? fileManager.removeItem(at: target)
                var parent = target.deletingLastPathComponent()
                while parent.path.count > folder.path.count && rmdir(parent.path) == 0 {  // only if it is empty
                    parent.deleteLastPathComponent()
                }
            }
        }
        shipped[recordedBuild] = assetsVersion
        shipped[recordedRoot] = installRoot
        let data = try JSONSerialization.data(withJSONObject: shipped, options: [.sortedKeys])
        try data.write(to: recordURL, options: [.atomic])
        rewritePlaceholders(in: folder, installRoot: installRoot, previousRoot: previousRoot)
        if let failure = failure {
            throw failure
        }
    }

    /// What the last update put in the folder. Nil with no record, or when `marker` names another
    /// build than the record: one that keeps no record has replaced the folder since.
    private func shippedRecord(_ recordURL: URL, marker: URL) -> [String: String]? {
        guard let data = try? Data(contentsOf: recordURL),
              let record = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            return nil
        }
        // etc's had no build in it before build 39.
        if let build = record[recordedBuild], build != recordedVersion(marker) {
            return nil
        }
        return record
    }

    private func recordedVersion(_ marker: URL) -> String? {
        (try? String(contentsOf: marker, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether a file is as an update left it, by the clock. An update wrote its marker after
    /// the files, and filled in the app's folder in some of them right after that.
    private func isUnchanged(_ file: URL, since marker: URL) -> Bool {
        func modified(_ url: URL) -> Date? {
            (try? fileManager.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        }
        guard let updated = modified(marker), let changed = modified(file) else {
            return false
        }
        return changed <= updated.addingTimeInterval(30)
    }

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// root's home, which /etc/passwd names, with the skeleton's shell startup file.
    private func ensureRootHome(bundleRoot: URL) {
        let rootHome = RuntimePaths.documentsDirectory.appendingPathComponent("var/root", isDirectory: true)
        do {
            try fileManager.createDirectory(at: rootHome, withIntermediateDirectories: true)
            let skelRc = bundleRoot.appendingPathComponent("etc/skel/.exshrc", isDirectory: false)
            let rootRc = rootHome.appendingPathComponent(".exshrc", isDirectory: false)
            if fileManager.fileExists(atPath: skelRc.path) && !fileManager.fileExists(atPath: rootRc.path) {
                try fileManager.copyItem(at: skelRc, to: rootRc)
            } else if let oldData = try? Data(contentsOf: rootRc),
                      let oldContents = String(data: oldData, encoding: .utf8) {
                // The same lines an earlier skeleton shipped, as for the user's ~/.exshrc.
                let migrated = migratedExshrcContents(oldContents)
                if migrated != oldContents {
                    try migrated.write(to: rootRc, atomically: true, encoding: .utf8)
                }
            }
        } catch {
            NSLog("PSCAL iOS: failed to ensure var/root: %@", error.localizedDescription)
        }
    }

    private func ensureEtcFileNamed(_ name: String,
                                    bundleRoot: URL,
                                    permissions: Int? = nil,
                                    executable: Bool = false,
                                    replaceExisting: Bool = false,
                                    replaceExistingIfDifferent: Bool = false) {
        let bundledEtc = bundleRoot.appendingPathComponent("etc", isDirectory: true)
        let bundleFile = bundledEtc.appendingPathComponent(name, isDirectory: false)
        guard fileManager.fileExists(atPath: bundleFile.path) else {
            return
        }
        let workspaceFile = RuntimePaths.workspaceEtcDirectory.appendingPathComponent(name, isDirectory: false)
        do {
            try ensureWorkspaceDirectoriesExist()
            if !fileManager.fileExists(atPath: workspaceFile.path) {
                try fileManager.copyItem(at: bundleFile, to: workspaceFile)
            } else if replaceExisting {
                try fileManager.removeItem(at: workspaceFile)
                try fileManager.copyItem(at: bundleFile, to: workspaceFile)
            } else if replaceExistingIfDifferent {
                let bundledData = try? Data(contentsOf: bundleFile)
                let workspaceData = try? Data(contentsOf: workspaceFile)
                let shouldReplace = (bundledData == nil || workspaceData == nil)
                    ? true
                    : (bundledData != workspaceData)
                if shouldReplace {
                    try fileManager.removeItem(at: workspaceFile)
                    try fileManager.copyItem(at: bundleFile, to: workspaceFile)
                }
            }
            if executable {
                try markExecutable(at: workspaceFile)
            }
            if let permissions = permissions {
                try fileManager.setAttributes([.posixPermissions: permissions], ofItemAtPath: workspaceFile.path)
            }
        } catch {
            NSLog("PSCAL iOS: failed to ensure etc/%@: %@", name, error.localizedDescription)
        }
    }

    private func ensureWorkspaceEtcSubdirectoryNamed(_ name: String) {
        let workspaceSubdirectory = RuntimePaths.workspaceEtcDirectory.appendingPathComponent(name, isDirectory: true)
        do {
            try ensureWorkspaceDirectoriesExist()
            var isDirectory: ObjCBool = false
            let exists = fileManager.fileExists(atPath: workspaceSubdirectory.path, isDirectory: &isDirectory)
            if !exists {
                try fileManager.createDirectory(at: workspaceSubdirectory, withIntermediateDirectories: true)
            } else if !isDirectory.boolValue {
                try fileManager.removeItem(at: workspaceSubdirectory)
                try fileManager.createDirectory(at: workspaceSubdirectory, withIntermediateDirectories: true)
            }
        } catch {
            NSLog("PSCAL iOS: failed to ensure etc/%@ directory: %@", name, error.localizedDescription)
        }
    }

    private func installWorkspaceRcScript() {
        guard let scriptData = embeddedRcScript.data(using: .utf8) else {
            NSLog("PSCAL iOS: failed to encode embedded rc script")
            return
        }
        let workspaceRc = RuntimePaths.workspaceEtcDirectory.appendingPathComponent("rc", isDirectory: false)
        do {
            try ensureWorkspaceDirectoriesExist()
            ensureWorkspaceEtcSubdirectoryNamed("service")
            let existing = try? Data(contentsOf: workspaceRc)
            if existing != scriptData {
                try scriptData.write(to: workspaceRc, options: [.atomic])
            }
            try markExecutable(at: workspaceRc)
        } catch {
            NSLog("PSCAL iOS: failed to install embedded etc/rc: %@", error.localizedDescription)
        }
    }

    private func copyMissingItems(from source: URL, to destination: URL) throws {
        let entries = try fileManager.contentsOfDirectory(atPath: source.path)
        for entry in entries where entry != ".DS_Store" {
            let sourceURL = source.appendingPathComponent(entry)
            let destinationURL = destination.appendingPathComponent(entry)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory) else {
                continue
            }
            if isDirectory.boolValue {
                if !fileManager.fileExists(atPath: destinationURL.path, isDirectory: nil) {
                    try fileManager.createDirectory(at: destinationURL, withIntermediateDirectories: true)
                }
                try copyMissingItems(from: sourceURL, to: destinationURL)
            } else if !fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
            }
        }
    }

    private func copyMissingItemsWithCount(from source: URL, to destination: URL) throws -> Int {
        var copiedCount = 0
        let entries = try fileManager.contentsOfDirectory(atPath: source.path)
        for entry in entries where entry != ".DS_Store" {
            let sourceURL = source.appendingPathComponent(entry)
            let destinationURL = destination.appendingPathComponent(entry)
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory) else {
                continue
            }
            if isDirectory.boolValue {
                var destinationIsDirectory: ObjCBool = false
                let destinationExists = fileManager.fileExists(atPath: destinationURL.path, isDirectory: &destinationIsDirectory)
                if !destinationExists {
                    try fileManager.createDirectory(at: destinationURL, withIntermediateDirectories: true)
                } else if !destinationIsDirectory.boolValue {
                    // Preserve existing non-directory entries.
                    continue
                }
                copiedCount += try copyMissingItemsWithCount(from: sourceURL, to: destinationURL)
            } else if !fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
                copiedCount += 1
            }
        }
        return copiedCount
    }

    /// Writes `source`'s contents to `destination` unless it already holds
    /// them. Returns whether it wrote.
    private func replaceIfChanged(_ destination: URL, with source: URL) throws -> Bool {
        let wanted = try Data(contentsOf: source)
        if let current = try? Data(contentsOf: destination), current == wanted {
            return false
        }
        try wanted.write(to: destination, options: [.atomic])
        return true
    }

    /// Makes `destination` a directory holding exactly the files in the flat
    /// directory `source`: writes any that are missing or differ and removes
    /// any that `source` lacks. Returns the number of files written.
    private func mirrorFiles(from source: URL, to destination: URL) throws -> Int {
        var isDirectory: ObjCBool = false
        if isSymbolicLink(at: destination) ||
            (fileManager.fileExists(atPath: destination.path, isDirectory: &isDirectory) && !isDirectory.boolValue) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        let entries = Set(try fileManager.contentsOfDirectory(atPath: source.path)).subtracting([".DS_Store"])
        for entry in try fileManager.contentsOfDirectory(atPath: destination.path) where !entries.contains(entry) {
            try fileManager.removeItem(at: destination.appendingPathComponent(entry))
        }
        var copiedCount = 0
        for entry in entries {
            if try replaceIfChanged(destination.appendingPathComponent(entry, isDirectory: false),
                                    with: source.appendingPathComponent(entry, isDirectory: false)) {
                copiedCount += 1
            }
        }
        return copiedCount
    }

    private func needsWorkspaceEtcRefresh() -> Bool {
        let workspaceEtc = RuntimePaths.workspaceEtcDirectory
        var isDirectory: ObjCBool = false
        let exists = fileManager.fileExists(atPath: workspaceEtc.path, isDirectory: &isDirectory)
        if !exists || isSymbolicLink(at: workspaceEtc) || !isDirectory.boolValue {
            return true;
        }
        guard let data = try? Data(contentsOf: RuntimePaths.workspaceEtcVersionMarker),
              let recorded = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !recorded.isEmpty else {
            return true
        }
        return recorded != assetsVersion
    }

    private func stageSimpleWebServerAssets(bundleRoot: URL) {
        let bundledHtdocs = bundleRoot.appendingPathComponent("lib/misc/simple_web_server/htdocs", isDirectory: true)
        guard fileManager.fileExists(atPath: bundledHtdocs.path) else { return }
        let targets: [URL] = [
            RuntimePaths.sandboxVarHtdocsDirectory,
            RuntimePaths.homeDirectory.appendingPathComponent("lib/misc/simple_web_server/htdocs", isDirectory: true)
        ]
        let items = (try? fileManager.contentsOfDirectory(at: bundledHtdocs, includingPropertiesForKeys: nil)) ?? []
        for target in targets {
            do {
                try fileManager.createDirectory(at: target, withIntermediateDirectories: true)
                for item in items {
                    let dst = target.appendingPathComponent(item.lastPathComponent)
                    if !fileManager.fileExists(atPath: dst.path) {
                        try fileManager.copyItem(at: item, to: dst)
                    }
                }
            } catch {
                NSLog("PSCAL iOS: failed to stage simple_web_server assets to %@: %@", target.path, error.localizedDescription)
            }
        }
    }

    private func configureRuntimeEnvironment(bundleRoot: URL) {
        let runtimePath = bundleRoot.path
        setenv("PSCALI_INSTALL_ROOT", runtimePath, 1)
        setenv("PSCAL_INSTALL_ROOT", runtimePath, 1)
        setenv("PSCAL_INSTALL_ROOT_RESOLVED", runtimePath, 1)
        setenv("PASCAL_LIB_DIR", bundleRoot.appendingPathComponent("lib/pascal").path, 1)
        setenv("CLIKE_LIB_DIR", bundleRoot.appendingPathComponent("lib/clike").path, 1)
        setenv("REA_LIB_DIR", bundleRoot.appendingPathComponent("lib/rea").path, 1)

        configureReaImportPath(bundleRoot: bundleRoot)

        let workspaceExamplesPath = RuntimePaths.examplesWorkspaceDirectory.path
        if fileManager.fileExists(atPath: workspaceExamplesPath) {
            setenv("PSCAL_EXAMPLES_ROOT", workspaceExamplesPath, 1)
        } else {
            let bundledExamples = bundleRoot.appendingPathComponent("Examples", isDirectory: true)
            if fileManager.fileExists(atPath: bundledExamples.path) {
                setenv("PSCAL_EXAMPLES_ROOT", bundledExamples.path, 1)
            }
        }

        let workspaceDocsPath = RuntimePaths.docsWorkspaceDirectory.path
        if fileManager.fileExists(atPath: workspaceDocsPath) {
            setenv("PSCALI_DOCS_ROOT", workspaceDocsPath, 1)
        } else {
            let bundledDocs = bundleRoot.appendingPathComponent("Docs", isDirectory: true)
            if fileManager.fileExists(atPath: bundledDocs.path) {
                setenv("PSCALI_DOCS_ROOT", bundledDocs.path, 1)
            }
        }

        let workspaceEtcPath = RuntimePaths.workspaceEtcDirectory.path
        if fileManager.fileExists(atPath: workspaceEtcPath) {
            setenv("PSCALI_ETC_ROOT", workspaceEtcPath, 1)
            setenv("PSCALI_WORDS_PATH", (workspaceEtcPath as NSString).appendingPathComponent("words"), 1)
        } else {
            let bundledEtc = bundleRoot.appendingPathComponent("etc", isDirectory: true)
            if fileManager.fileExists(atPath: bundledEtc.path) {
                setenv("PSCALI_ETC_ROOT", bundledEtc.path, 1)
                setenv("PSCALI_WORDS_PATH", bundledEtc.appendingPathComponent("words").path, 1)
            }
        }
        if let etcRootCString = getenv("PSCALI_ETC_ROOT"),
           let etcRoot = String(validatingUTF8: etcRootCString), !etcRoot.isEmpty {
            let termcapPath = (etcRoot as NSString).appendingPathComponent("termcap")
            setenv("TERMCAP", termcapPath, 1)
            let terminfoPath = (etcRoot as NSString).appendingPathComponent("terminfo")
            setenv("TERMINFO", terminfoPath, 1)
        }

        let runtimeRoot = RuntimePaths.runtimeRootDirectory.path
        setenv("PSCALI_SYSFILES_ROOT", runtimeRoot, 1)
        let tmpPath = RuntimePaths.tmpDirectory.path
        setenv("TMPDIR", tmpPath, 1)
        setenv("SESSIONPATH", "\(tmpPath):~:.", 1)
        let workspaceDefaultFontPath = "/fonts/Roboto/static/Roboto-Regular.ttf"
        let bundledDefaultFontPath = bundleRoot
            .appendingPathComponent("fonts/Roboto/static/Roboto-Regular.ttf")
            .path
        setenv("PSCAL_FONT_PATH", workspaceDefaultFontPath, 1)
        setenv("PSCAL_DEFAULT_FONT", bundledDefaultFontPath, 1)
        let workspaceSoundPath = "/lib/sounds:/home/lib/sounds"
        let bundledSoundPath = bundleRoot.appendingPathComponent("lib/sounds").path
        setenv("PSCAL_SOUND_PATH", "\(workspaceSoundPath):\(bundledSoundPath)", 1)
        // Preferred docroot for sample web server inside sandbox.
        setenv("PSCALI_TEMP_DIR", RuntimePaths.sandboxVarHtdocsDirectory.path, 1)
        setenv("HOME", RuntimePaths.homeDirectory.path, 1)
        setenv("TERM", "xterm-256color", 1)
        setenv("COLORTERM", "truecolor", 1)
        let processInfo = ProcessInfo.processInfo
        setenv("PSCAL_CPU_COUNT", String(processInfo.processorCount), 1)
        setenv("PSCAL_ACTIVE_CPU_COUNT", String(processInfo.activeProcessorCount), 1)
    }

    private func configureReaImportPath(bundleRoot: URL) {
        var components: [String] = []
        if let cString = getenv("REA_IMPORT_PATH"), cString.pointee != 0 {
            if let current = String(validatingUTF8: cString), !current.isEmpty {
                components.append(current)
            }
        }

        components.append(bundleRoot.appendingPathComponent("lib/rea").path)

        let joined = components.joined(separator: ":")
        setenv("REA_IMPORT_PATH", joined, 1)
    }

    private func ensureDocumentsDirectoryExists() throws {
        if !fileManager.fileExists(atPath: RuntimePaths.documentsDirectory.path) {
            try fileManager.createDirectory(at: RuntimePaths.documentsDirectory,
                                            withIntermediateDirectories: true)
        }
    }

    private func installSkelHomeIfNeeded() {
        guard let bundleRoot = Bundle.main.resourceURL else {
            return
        }
        let skel = bundleRoot.appendingPathComponent("etc/skel", isDirectory: true)
        let home = RuntimePaths.homeDirectory
        guard fileManager.fileExists(atPath: skel.path) else {
            return
        }
        do {
            let entries = try fileManager.contentsOfDirectory(atPath: skel.path)
            for entry in entries where entry != ".DS_Store" {
                let source = skel.appendingPathComponent(entry)
                let destination = home.appendingPathComponent(entry)
                syncSkelEntry(from: source, to: destination, isExshrc: (entry == ".exshrc"))
            }
        } catch {
            NSLog("PSCAL iOS: failed to enumerate skel dir: %@", error.localizedDescription)
        }
    }

    private func syncSkelEntry(from source: URL, to destination: URL, isExshrc: Bool) {
        guard let data = try? Data(contentsOf: source),
              let newContents = String(data: data, encoding: .utf8) else {
            return
        }
        let desiredContents = isExshrc ? migratedExshrcContents(newContents) : newContents
        if !fileManager.fileExists(atPath: destination.path) {
            do {
                try desiredContents.write(to: destination, atomically: true, encoding: .utf8)
            } catch {
                NSLog("PSCAL iOS: failed to write %@: %@", destination.lastPathComponent, error.localizedDescription)
            }
            return
        }
        // Preserve user-managed ~/.exshrc across launches. If users remove it entirely,
        // the missing-file path above will seed a fresh copy from etc/skel.
        if isExshrc {
            guard let oldData = try? Data(contentsOf: destination),
                  let oldContents = String(data: oldData, encoding: .utf8) else {
                return
            }
            let migratedContents = migratedExshrcContents(oldContents)
            guard migratedContents != oldContents else {
                return
            }
            do {
                try migratedContents.write(to: destination, atomically: true, encoding: .utf8)
            } catch {
                NSLog("PSCAL iOS: failed to migrate %@: %@", destination.lastPathComponent, error.localizedDescription)
            }
            return
        }
        // For other skel entries, only overwrite when contents differ.
        guard let oldData = try? Data(contentsOf: destination),
              let oldContents = String(data: oldData, encoding: .utf8),
              oldContents != desiredContents else {
            return
        }
        do {
            try desiredContents.write(to: destination, atomically: true, encoding: .utf8)
        } catch {
            NSLog("PSCAL iOS: failed to update %@: %@", destination.lastPathComponent, error.localizedDescription)
        }
    }

    private func migratedExshrcContents(_ contents: String) -> String {
        // Each (pattern, replacement) matches only what an earlier build shipped, so an edited line stays.
        let rules: [(String, String)] = [
            (#"(?m)^[ \t]*if \[ "\$\{PSCALSHELL_THREAD_METRICS:-0\}" != "0" \]; then\n[ \t]*echo "\[exsh\] worker pool snapshot"\n[ \t]*threadpool_report\n[ \t]*fi\n?"#, ""),
            // PATH named the app's bin by the device's path; /bin, prepended after it, is the same folder.
            (#"(?m)^([ \t]*)docroot="\$\{PSCALI_CONTAINER_ROOT\}/Documents"[ \t]*$"#, "$1docroot=\"\""),
            (#"(?m)^[ \t]*if \[ -n "\$\{PSCALI_CONTAINER_ROOT:-\}" \]; then\n[ \t]*path_prepend "\$\{PSCALI_CONTAINER_ROOT\}/Documents/bin"\n[ \t]*fi\n?"#, ""),
        ]
        var updated = contents
        for (pattern, template) in rules {
            guard let regex = try? NSRegularExpression(pattern: pattern) else {
                continue
            }
            let range = NSRange(updated.startIndex..<updated.endIndex, in: updated)
            updated = regex.stringByReplacingMatches(in: updated,
                                                     options: [],
                                                     range: range,
                                                     withTemplate: template)
        }
        guard updated != contents else {
            return contents
        }
        var normalized = updated
        while normalized.contains("\n\n\n") {
            normalized = normalized.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        return normalized
    }

    private func writeWorkspaceExamplesVersionMarker() throws {
        let data = (assetsVersion + "\n").data(using: .utf8) ?? Data()
        try data.write(to: RuntimePaths.workspaceExamplesVersionMarker, options: [.atomic])
    }

    private func needsWorkspaceDocsRefresh() -> Bool {
        let workspaceDocs = RuntimePaths.docsWorkspaceDirectory
        var isDirectory: ObjCBool = false
        let exists = fileManager.fileExists(atPath: workspaceDocs.path, isDirectory: &isDirectory)
        if !exists {
            return true
        }
        if isSymbolicLink(at: workspaceDocs) {
            return true
        }
        if !isDirectory.boolValue || directoryIsEmpty(workspaceDocs) {
            return true
        }
        guard let data = try? Data(contentsOf: RuntimePaths.workspaceDocsVersionMarker),
              let recorded = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !recorded.isEmpty else {
            return true
        }
        return recorded != assetsVersion
    }

    private func writeWorkspaceDocsVersionMarker() throws {
        let data = (assetsVersion + "\n").data(using: .utf8) ?? Data()
        try data.write(to: RuntimePaths.workspaceDocsVersionMarker, options: [.atomic])
    }

    private func writeWorkspaceEtcVersionMarker() throws {
        try ensureWorkspaceDirectoriesExist()
        let data = (assetsVersion + "\n").data(using: .utf8) ?? Data()
        try data.write(to: RuntimePaths.workspaceEtcVersionMarker, options: [.atomic])
    }

    private func writeWorkspaceBinVersionMarker() throws {
        try ensureWorkspaceDirectoriesExist()
        let data = (assetsVersion + "\n").data(using: .utf8) ?? Data()
        try data.write(to: RuntimePaths.workspaceBinVersionMarker, options: [.atomic])
    }

    private func markExecutable(at url: URL) throws {
        try fileManager.setAttributes([.posixPermissions: NSNumber(value: Int16(0o755))],
                                      ofItemAtPath: url.path)
    }

    private func isSymbolicLink(at url: URL) -> Bool {
        return (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil
    }

    private func directoryIsEmpty(_ url: URL) -> Bool {
        guard let enumerator = fileManager.enumerator(atPath: url.path) else {
            return true
        }
        for case let item as String in enumerator {
            if item == ".DS_Store" {
                continue
            }
            return false
        }
        return true
    }

    /// Fills in the app's folder in the files that name it, and corrects it where they name the one
    /// an earlier build was in: a file its owner changed keeps working after an update.
    private func rewritePlaceholders(in directory: URL, installRoot: String, previousRoot: String? = nil) {
        guard let enumerator = fileManager.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            return
        }

        let named = installRootTokens + [previousRoot ?? ""].filter { !$0.isEmpty && $0 != installRoot }
        // With no record to say where it was: an app's folder on iOS.
        let earlierRoot = #"[^\s"'`]*/Bundle/Application/[0-9A-Fa-f-]{36}/[^/\s"'`]+\.app"#

        for case let fileURL as URL in enumerator {
            do {
                let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
                if values.isRegularFile != true {
                    continue
                }
                let original = try String(contentsOf: fileURL, encoding: .utf8)
                var updated = original
                for name in named where updated.contains(name) {
                    updated = updated.replacingOccurrences(of: name, with: installRoot)
                }
                if previousRoot == nil && updated.contains("/Bundle/Application/") {
                    updated = updated.replacingOccurrences(of: earlierRoot, with: NSRegularExpression.escapedTemplate(for: installRoot),
                                                           options: .regularExpression)
                }
                if updated != original {
                    try updated.write(to: fileURL, atomically: true, encoding: .utf8)
                }
            } catch {
                continue
            }
        }
    }

    private func ensureWorkspaceDirectoriesExist() throws {
        try ensureDocumentsDirectoryExists()
        let requiredDirectories = [
            RuntimePaths.homeDirectory,
            RuntimePaths.tmpDirectory,
            RuntimePaths.sandboxVarLogDirectory
        ]
        for directory in requiredDirectories {
            if !fileManager.fileExists(atPath: directory.path) {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            }
        }
    }

    private func migrateLegacySysfilesIfNeeded() {
        let legacyRoot = RuntimePaths.legacySysfilesDirectory
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: legacyRoot.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return
        }

        do {
            let entries = try fileManager.contentsOfDirectory(atPath: legacyRoot.path)
            if entries.isEmpty {
                try fileManager.removeItem(at: legacyRoot)
                return
            }

            try ensureDocumentsDirectoryExists()
            for entry in entries {
                let source = legacyRoot.appendingPathComponent(entry)
                let destination = RuntimePaths.documentsDirectory.appendingPathComponent(entry)
                if fileManager.fileExists(atPath: destination.path) {
                    continue
                }
                try fileManager.moveItem(at: source, to: destination)
            }
            try fileManager.removeItem(at: legacyRoot)
            NSLog("PSCAL iOS: migrated legacy sysfiles hierarchy into %@", RuntimePaths.documentsDirectory.path)
        } catch {
            NSLog("PSCAL iOS: failed to migrate legacy sysfiles content: %@", error.localizedDescription)
        }
    }

    // Migrate old locations (home/bin, home/src/*) into workspace root.
    private func migrateLegacyBinIfNeeded() {
        let oldBin = RuntimePaths.homeDirectory.appendingPathComponent("bin", isDirectory: true)
        guard fileManager.fileExists(atPath: oldBin.path) else { return }
        let newBin = RuntimePaths.workspaceBinDirectory
        if fileManager.fileExists(atPath: newBin.path) { return }
        do {
            try fileManager.moveItem(at: oldBin, to: newBin)
        } catch {
            NSLog("PSCAL iOS: failed to migrate legacy bin: %@", error.localizedDescription)
        }
    }

    private func migrateLegacySrcIfNeeded() {
        let oldCompiler = RuntimePaths.homeDirectory.appendingPathComponent("src/compiler", isDirectory: true)
        let oldCore = RuntimePaths.homeDirectory.appendingPathComponent("src/core", isDirectory: true)
        let newCompiler = RuntimePaths.workspaceSrcCompilerDirectory
        let newCore = RuntimePaths.workspaceSrcCoreDirectory
        do {
            if fileManager.fileExists(atPath: oldCompiler.path) && !fileManager.fileExists(atPath: newCompiler.path) {
                try fileManager.createDirectory(at: newCompiler.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.moveItem(at: oldCompiler, to: newCompiler)
            }
            if fileManager.fileExists(atPath: oldCore.path) && !fileManager.fileExists(atPath: newCore.path) {
                try fileManager.createDirectory(at: newCore.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fileManager.moveItem(at: oldCore, to: newCore)
            }
        } catch {
            NSLog("PSCAL iOS: failed to migrate legacy src: %@", error.localizedDescription)
        }
    }

    // Keep in sync with the repository's etc/rc; installWorkspaceRcScript writes it over the workspace copy.
    private let embeddedRcScript: String = """
#!/bin/exsh

# Basic init bootstrap for iOS/iPadOS service-mode validation.
etc_root="${PSCALI_ETC_ROOT:-/etc}"
service_dir_real="$etc_root/service"
service_dir="/etc/service"

log_dir="/var/log"
if ! mkdir -p "$log_dir" 2>/dev/null; then
    sandbox_root=""
    if [ -n "$etc_root" ]; then
        sandbox_root="$(dirname "$etc_root")"
    fi
    if [ -z "$sandbox_root" ] && [ -n "$PATH_TRUNCATE" ]; then
        sandbox_root="$PATH_TRUNCATE"
    fi
    if [ -z "$sandbox_root" ] && [ -n "$PSCALI_CONTAINER_ROOT" ]; then
        sandbox_root="$PSCALI_CONTAINER_ROOT/Documents"
    fi
    if [ -n "$sandbox_root" ]; then
        log_dir="$sandbox_root/var/log"
        mkdir -p "$log_dir"
    fi
fi

rm -f "$log_dir"/rc-nodate-*.log 2>/dev/null

stamp="pid$$"
log="$log_dir/rc-${stamp}.log"
cwd="$(pwd 2>/dev/null)"
if [ -z "$cwd" ]; then
    cwd="(unknown)"
fi
echo "smallclue /etc/rc start" > "$log" 2>&1
echo "pid=$$" >> "$log" 2>&1
echo "stamp=$stamp" >> "$log" 2>&1
echo "date=$(date 2>/dev/null)" >> "$log" 2>&1
echo "cwd=$cwd" >> "$log" 2>&1
echo "etc_root=$etc_root" >> "$log" 2>&1
echo "service_dir=$service_dir" >> "$log" 2>&1
echo "service_dir_real=$service_dir_real" >> "$log" 2>&1
echo "log_dir=$log_dir" >> "$log" 2>&1
echo "rc_format=v2" >> "$log" 2>&1

# Keep a lightweight heartbeat so we can verify init+rc lifecycle over time.
(
    while true; do
        sleep 600
        echo "heartbeat date=$(date 2>/dev/null)" >> "$log" 2>&1
    done
) &
echo "heartbeat logger pid=$!" >> "$log" 2>&1

if mkdir -p "$service_dir_real" 2>/dev/null; then
    runit "$service_dir" >> "$log" 2>&1 &
    echo "runit started pid=$!" >> "$log" 2>&1
else
    echo "failed to create service directory; skipping runit startup" >> "$log" 2>&1
fi

echo "smallclue /etc/rc done" >> "$log" 2>&1
exit 0
"""
}
