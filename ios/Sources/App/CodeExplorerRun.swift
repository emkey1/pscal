// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The Code Explorer's program, running a step at a time in a terminal of its own.
// The commands and the states that answer them are in vm/step.h, in pscal-core.

import Foundation

/// The VM before an instruction, or at the program's end.
struct ExploredState: Decodable {
    struct Value: Decodable, Equatable {
        let slot: Int?
        let name: String?
        let type: String
        let value: String
    }

    struct Frame: Decodable {
        let name: String
        let routine: Int
        let at: Int
        let line: Int?
        let locals: [Value]
        let stack: [Value]
    }

    let step: Int
    let at: Int?
    let line: Int?
    let file: String?
    let frames: [Frame]?
    let globals: [Value]
    let ended: Bool?
}

@MainActor
final class CodeExplorerRun {
    let session: ShellRuntimeSession
    private let states: Int32, commands: Int32
    private let source: DispatchSourceRead
    private let paths: [String]
    private var open = true

    /// Nil when it can't be started. `command` is what runs the program, given the two options.
    init?(folder: String, command: (_ options: String) -> String, received: @escaping @MainActor (ExploredState) -> Void) {
        let id = PSCALRuntimeNextSessionId()
        let names = ["/tmp/explorer-\(id).states", "/tmp/explorer-\(id).steps"]
        paths = names.map { AppPaths.documents.path + $0 }
        // Held open for both ways, neither end waits for the other to come.
        let pipes = paths.map { path in mkfifo(path, 0o600) == 0 ? Darwin.open(path, O_RDWR | O_NONBLOCK | O_CLOEXEC) : -1 }
        (states, commands) = (pipes[0], pipes[1])
        session = ShellRuntimeSession(sessionId: id, argv: ["exsh", "-c", "cd \(folder) && " + command("--step=\(names[0]) --step-from=\(names[1])")])
        source = DispatchSource.makeReadSource(fileDescriptor: max(states, 0), queue: DispatchQueue(label: "explorer.states"))
        guard states >= 0, commands >= 0 else {
            source.activate()
            source.cancel()
            pipes.filter { $0 >= 0 }.forEach { Darwin.close($0) }
            paths.forEach { unlink($0) }
            return nil
        }
        var unread = Data()
        let states = states, commands = commands
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 65536)
            let count = read(states, &buffer, buffer.count)
            guard count > 0 else { return }
            unread.append(contentsOf: buffer[..<count])
            while let end = unread.firstIndex(of: UInt8(ascii: "\n")) {
                let state = try? JSONDecoder().decode(ExploredState.self, from: unread[..<end])
                unread = Data(unread[(end + 1)...])
                if let state { DispatchQueue.main.async { received(state) } }
            }
        }
        source.setCancelHandler {
            Darwin.close(states)
            Darwin.close(commands)
        }
        source.activate()
        session.updateTerminalSize(columns: 80, rows: 12)
        session.setViewVisible(true)
        guard session.start() else {
            close()
            return nil
        }
    }

    func send(_ command: String) {
        guard open else { return }
        let line = command + "\n"
        _ = line.withCString { write(commands, $0, strlen($0)) }
    }

    /// Ends the program if it still runs; its terminal keeps what it wrote.
    func close() {
        guard open else { return }
        open = false
        if session.exitStatus == nil { session.requestClose() }
        source.cancel()
        paths.forEach { unlink($0) }
    }
}
