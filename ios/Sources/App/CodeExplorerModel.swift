// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The Code Explorer's program: what its front end says each step of the compile did
// (--explore, compiler/explore.h in pscal-core), and what is marked in all of them.

import Combine
import Foundation

enum ExploredLanguage: String, CaseIterable, Identifiable {
    case pascal, clike, rea, aether

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pascal: return "Pascal"
        case .clike: return "CLike"
        case .rea: return "Rea"
        case .aether: return "Aether"
        }
    }

    /// By the file's ending, or the front end its first line names.
    init?(path: String, text: String) {
        switch (path as NSString).pathExtension.lowercased() {
        case "pas", "pp", "p", "pl", "dpr", "lpr": self = .pascal
        case "cl", "c": self = .clike
        case "rea": self = .rea
        case "aether", "ae": self = .aether
        default:
            guard text.hasPrefix("#!"),
                  let named = ExploredLanguage.allCases.first(where: { (text.prefix { $0 != "\n" }).contains($0.rawValue) })
            else { return nil }
            self = named
        }
    }
}

struct ExploredToken: Decodable {
    let line: Int
    let column: Int
    let at: Int
    let length: Int
    let kind: String
    let text: String

    var bytes: Range<Int> { at..<(at + length) }
}

struct ExploredNode: Decodable {
    let depth: Int
    let node: String
    let role: String?
    let line: Int?
    let column: Int?
    let text: String?
    let type: String?
    /// The end of its subtree in the tree's list.
    var end = 0
    /// Where its own word is in the source.
    var at: Int?
    /// The first and last line of its subtree, and the words that start and end it.
    var lines: ClosedRange<Int>?
    var words: ClosedRange<Int>?
    /// What the step before had here instead.
    var change: Change?

    enum Change: Equatable {
        case new
        /// It had no type yet.
        case typed
        case was(String)
    }

    private enum CodingKeys: String, CodingKey { case depth, node, role, line, column, text, type }

    var label: String { text.map { "\(node) \($0)" } ?? node }
}

struct ExploredTree {
    let stage: String
    var nodes: [ExploredNode]

    var title: String {
        switch stage {
        case "parsed": return "As parsed"
        case "checked": return "Checked"
        case "optimized": return "Optimized"
        case "shared": return "For the compiler"
        default: return stage
        }
    }

    func parent(of index: Int) -> Int? {
        guard nodes[index].depth > 0 else { return nil }
        return nodes[..<index].lastIndex { $0.depth < nodes[index].depth }
    }

    func children(of index: Int) -> [Int] {
        var found: [Int] = []
        var next = index + 1
        while next < nodes[index].end {
            found.append(next)
            next = nodes[next].end
        }
        return found
    }
}

struct ExploredInstruction: Decodable {
    let at: Int
    let op: String
    var line: Int?
    let bytes: String
    let operands: String?
    let to: Int?
    /// The unit or module it comes from, when that isn't the program itself.
    var file: String?

    private enum CodingKeys: String, CodingKey { case at, op, line, bytes, operands, to }

    var length: Int { bytes.utf8.count / 2 }
}

struct ExploredCode: Decodable {
    struct File: Decodable { let from: Int; let file: String? }
    struct Routine: Decodable { let at: Int; let name: String }
    struct Constant: Decodable { let type: String; let value: String? }
    struct Local: Decodable { let routine: Int; let slot: Int; let line: Int; let name: String }

    let files: [File]
    let routines: [Routine]
    var instructions: [ExploredInstruction]
    let constants: [Constant]
    let globals: [String]
    let locals: [Local]?
}

extension ExploredCode {
    /// The variable whose slot a LOCAL instruction names. A slot may be used again for a later variable.
    func local(of instruction: ExploredInstruction) -> String? {
        guard instruction.op.contains("LOCAL"), let locals, let operands = instruction.operands,
              let slot = Int((operands.hasPrefix("Slot:") ? operands.dropFirst(5) : operands[...]).prefix { $0.isNumber }),
              let routine = routines.last(where: { $0.at <= instruction.at })?.at else { return nil }
        let named = locals.filter { $0.routine == routine && $0.slot == slot }
        return (named.last { $0.line <= instruction.line ?? .max } ?? named.first)?.name
    }
}

extension ExploredCode.Constant {
    /// Text shows where it starts and ends.
    var shown: String {
        type.hasSuffix("STRING") || type.hasSuffix("CHAR") ? "\u{201C}\(value ?? "")\u{201D}" : value ?? ""
    }
}

struct ExploredRun: Decodable {
    let at: Int
    let op: String
    let length: Int
}

/// Every step of one compile.
struct ExploredProgram {
    var text = ""
    var lines: [Substring] = [""]
    var lineStarts = [0]
    var tokens: [ExploredToken] = []
    var trees: [ExploredTree] = []
    var code: ExploredCode?
    var fused: [Int: ExploredRun] = [:]
    var ok = false

    private struct Head: Decodable { let explore: Int; let text: String }
    private struct Tokens: Decodable { let tokens: [ExploredToken] }
    private struct Tree: Decodable { let tree: String; let nodes: [ExploredNode] }
    private struct Fused: Decodable { let fused: [ExploredRun] }
    private struct End: Decodable { let ok: Bool }

    init() {}

    /// The source alone, before or without a compile.
    init(text: String) { setText(text) }

    init(steps: Data) throws {
        let decoder = JSONDecoder()
        for line in steps.split(separator: UInt8(ascii: "\n")) {
            // Each line's first key says which step it is.
            let key = String(decoding: line.dropFirst(2).prefix { $0 != UInt8(ascii: "\"") }, as: UTF8.self)
            switch key {
            case "explore":
                let head = try decoder.decode(Head.self, from: line)
                guard head.explore == 1 else { throw CocoaError(.fileReadUnknown) }
                setText(head.text)
            case "tokens": tokens = try decoder.decode(Tokens.self, from: line).tokens
            case "tree": try add(decoder.decode(Tree.self, from: line))
            case "code":
                if line.starts(with: Data("{\"code\":\"compiled\"".utf8)) {
                    code = try decoder.decode(ExploredCode.self, from: line)
                    nameFiles()
                } else if line.starts(with: Data("{\"code\":\"loaded\"".utf8)) {
                    for run in try decoder.decode(Fused.self, from: line).fused { fused[run.at] = run }
                }
            case "end": ok = try decoder.decode(End.self, from: line).ok
            default: break // A step newer than this window.
            }
        }
    }

    private mutating func setText(_ new: String) {
        text = new
        lines = new.split(separator: "\n", omittingEmptySubsequences: false)
        lineStarts = lines.reduce(into: [0]) { $0.append($0.last! + $1.utf8.count + 1) }.dropLast()
    }

    private mutating func nameFiles() {
        guard var code, !code.files.isEmpty else { return }
        var span = 0
        for index in code.instructions.indices {
            while span + 1 < code.files.count, code.files[span + 1].from <= code.instructions[index].at { span += 1 }
            code.instructions[index].file = code.files[span].file
            // What the compiler gave no line belongs to the instruction before it.
            if index > 0, code.instructions[index].line == nil, code.instructions[index].file == code.instructions[index - 1].file {
                code.instructions[index].line = code.instructions[index - 1].line
            }
        }
        self.code = code
    }

    private mutating func add(_ step: Tree) {
        var nodes = step.nodes
        var open: [Int] = []
        for index in nodes.indices {
            while let last = open.last, nodes[last].depth >= nodes[index].depth { nodes[open.removeLast()].end = index }
            open.append(index)
            if let line = nodes[index].line, let column = nodes[index].column, lineStarts.indices.contains(line - 1) {
                nodes[index].at = lineStarts[line - 1] + column - 1
            }
        }
        for index in open { nodes[index].end = nodes.count }
        // Children come after their parent, so from the back each subtree is known in time.
        func join(_ one: ClosedRange<Int>?, _ other: ClosedRange<Int>?) -> ClosedRange<Int>? {
            guard let one, let other else { return one ?? other }
            return min(one.lowerBound, other.lowerBound)...max(one.upperBound, other.upperBound)
        }
        var parents = [Int?](repeating: nil, count: nodes.count)
        open = []
        for index in nodes.indices {
            while let last = open.last, nodes[last].end <= index { open.removeLast() }
            parents[index] = open.last
            open.append(index)
        }
        for index in nodes.indices.reversed() {
            nodes[index].lines = join(nodes[index].lines, nodes[index].line.map { $0...$0 })
            nodes[index].words = join(nodes[index].words, nodes[index].at.map { $0...$0 })
            if let parent = parents[index] {
                nodes[parent].lines = join(nodes[parent].lines, nodes[index].lines)
                nodes[parent].words = join(nodes[parent].words, nodes[index].words)
            }
        }
        var tree = ExploredTree(stage: step.tree, nodes: nodes)
        // The shared tree is made of other kinds of node than the one before it.
        if let before = trees.last, step.tree != "shared" { tree.markChanges(since: before) }
        trees.append(tree)
    }
}

private extension ExploredTree {
    mutating func markChanges(since before: ExploredTree) {
        guard !nodes.isEmpty, !before.nodes.isEmpty else { return }
        func same(_ old: ExploredNode, _ new: ExploredNode) -> Bool {
            old.node == new.node && old.text == new.text && old.line == new.line && old.role == new.role
        }
        var pairs = [(0, 0)]
        while let (old, new) = pairs.popLast() {
            if !same(before.nodes[old], nodes[new]) {
                nodes[new].change = .was(before.nodes[old].label)
            } else if before.nodes[old].type != nodes[new].type {
                nodes[new].change = before.nodes[old].type.map { .was($0) } ?? .typed
            }
            var olds = before.children(of: old)[...]
            let news = children(of: new)
            for (position, child) in news.enumerated() {
                if let match = olds.firstIndex(where: { same(before.nodes[$0], nodes[child]) }) {
                    pairs.append((olds[match], child))
                    olds = olds[(match + 1)...]
                } else if let first = olds.first, olds.count == news.count - position {
                    // As many are left on both sides: this one took the other's place.
                    pairs.append((first, child))
                    olds = olds.dropFirst()
                } else {
                    nodes[child].change = .new
                }
            }
        }
    }
}

@MainActor
final class CodeExplorerModel: ObservableObject {
    enum Pane: String, CaseIterable, Identifiable {
        case source, tokens, tree, bytecode, loaded, data, execution

        var id: String { rawValue }

        var title: String {
            switch self {
            case .source: return "Source"
            case .tokens: return "Tokens"
            case .tree: return "Syntax Tree"
            case .bytecode: return "Bytecode"
            case .loaded: return "As Loaded"
            case .data: return "Constants and Globals"
            case .execution: return "Execution"
            }
        }
    }

    /// What is marked in every pane: whole lines, or a stretch of the source within them.
    struct Mark: Equatable {
        var lines: ClosedRange<Int>
        var bytes: Range<Int>?
        /// The pane it was picked in, which doesn't scroll to it.
        var from: Pane

        func covers(line: Int?, bytes other: Range<Int>?) -> Bool {
            guard let line, lines.contains(line) else { return false }
            guard let bytes else { return true }
            return other.map { $0.overlaps(bytes) || bytes.contains($0.lowerBound) } ?? false
        }
    }

    /// The program's path in the VM.
    let path: String
    @Published private(set) var program = ExploredProgram()
    @Published private(set) var compiling = false
    /// What the front end printed, and why there may be nothing to show.
    @Published private(set) var messages = ""
    @Published private(set) var mark: Mark?
    @Published private(set) var language: ExploredLanguage?
    /// What the two columns beside the source show, and how the tree is shown.
    @Published var middle = Pane.tree
    @Published var right = Pane.bytecode
    @Published var stage = "parsed"
    @Published var drawn = false
    @Published var optimizes = true { didSet { if optimizes != oldValue { compile() } } }

    /// The program, started and not put away, and where it is.
    @Published private(set) var run: CodeExplorerRun?
    @Published private(set) var state: ExploredState?
    /// The stop before, to show what the last step changed.
    @Published private(set) var before: ExploredState?
    /// On its way to the next stop.
    @Published private(set) var runs = false
    @Published private(set) var exited = false
    @Published private(set) var slowly = false
    /// Seconds between steps when it goes slowly.
    @Published var pace = 0.5
    private var slowStep = Step.line
    private var runEnded: AnyCancellable?

    private var session: ShellRuntimeSession?
    private var ended: AnyCancellable?
    private var watch: Timer?
    private var compiled: Date?

    init(path: String) {
        self.path = path
        let text = (try? Data(contentsOf: file)).map { String(decoding: $0, as: UTF8.self) } ?? ""
        program = ExploredProgram(text: text)
        language = ExploredLanguage(path: path, text: text)
        compile()
        // The file is the user's to edit in any editor: a saved change shows here by itself.
        watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            Task { @MainActor in
                if let saved = self.modified, saved != self.compiled { self.compile() }
            }
        }
    }

    func close() {
        watch?.invalidate()
        session?.requestClose()
        run?.close()
    }

    /// The same file as the Mac or iPad has it.
    private var file: URL { AppPaths.documents.appendingPathComponent(String(path.drop { $0 == "/" })) }

    private var modified: Date? {
        try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date
    }

    var name: String { (path as NSString).lastPathComponent }

    func setLanguage(_ new: ExploredLanguage) {
        language = new
        compile()
    }

    // MARK: Compiling

    func compile() {
        guard let language else {
            messages = "\(name) doesn't look like a Pascal, CLike or Rea program. Pick its language to compile it."
            return
        }
        guard !compiling else { return }
        stopRun()
        compiling = true
        compiled = modified
        let id = PSCALRuntimeNextSessionId()
        let steps = "/tmp/explorer-\(id).json", errors = "/tmp/explorer-\(id).txt"
        let folder = (path as NSString).deletingLastPathComponent
        let command = "cd \(quoted(folder)) && " + frontEnd(language, "--explore=\(steps)") + " 2> \(errors) < /dev/null"
        let session = ShellRuntimeSession(sessionId: id, argv: ["exsh", "-c", command])
        self.session = session
        session.updateTerminalSize(columns: 80, rows: 24)
        ended = session.$exitStatus.compactMap { $0 }.first().receive(on: DispatchQueue.main).sink { [weak self] status in
            self?.finish(steps: steps, errors: errors, status: status)
        }
        if !session.start() { finish(steps: steps, errors: errors, status: 255) }
    }

    private func finish(steps: String, errors: String, status: Int32) {
        guard compiling else { return }
        ended = nil
        session = nil
        let files = [steps, errors].map { AppPaths.documents.appendingPathComponent(String($0.dropFirst())) }
        Task.detached(priority: .userInitiated) {
            let data = files.map { try? Data(contentsOf: $0) }
            files.forEach { try? FileManager.default.removeItem(at: $0) }
            let result = Result { try ExploredProgram(steps: data[0] ?? Data()) }
            let printed = data[1].map { String(decoding: $0, as: UTF8.self) } ?? ""
            await MainActor.run {
                self.compiling = false
                self.messages = printed.trimmingCharacters(in: .newlines)
                switch result {
                case .success(let program) where !program.tokens.isEmpty: self.program = program
                case .success: if printed.isEmpty { self.messages = "The compiler ended with status \(status) and showed nothing." }
                case .failure(let error): self.messages += "\nWhat the compiler showed can't be read: \(error)"
                }
                if let mark = self.mark, mark.lines.upperBound > self.program.lines.count { self.mark = nil }
            }
        }
    }

    private func frontEnd(_ language: ExploredLanguage, _ options: String) -> String {
        "\(language.rawValue)\(optimizes ? "" : " -O0") \(options) \(quoted(name))"
    }

    private func quoted(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    // MARK: Running

    enum Step: String {
        case instruction = "step", line, over, out, run, pause
    }

    var canRun: Bool { program.ok && !compiling }
    /// Stopped before an instruction, with a command to give.
    var isStopped: Bool { run != nil && !runs && state?.ended != true }

    /// Starts the program, stopped at its first instruction.
    func startRun() {
        guard canRun, let language else { return }
        stopRun()
        state = nil
        before = nil
        run = CodeExplorerRun(folder: quoted((path as NSString).deletingLastPathComponent), command: { frontEnd(language, $0) }) { [weak self] in
            self?.show($0)
        }
        guard let run else {
            messages = "The program can't be started: \(String(cString: strerror(errno)))"
            return
        }
        runs = true
        if middle != .execution { right = .execution }
        if middle != .loaded { middle = .bytecode }
        // One that ends at once, by Halt say, leaves no last state.
        runEnded = run.session.$exitStatus.compactMap { $0 }.first().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            self.runs = false
            self.slowly = false
            self.exited = true
        }
        exited = false
    }

    func stopRun() {
        run?.close()
        run = nil
        runEnded = nil
        runs = false
        slowly = false
        state = nil
        before = nil
    }

    func step(_ step: Step) {
        slowly = false
        give(step.rawValue)
    }

    func run(toLine line: Int) { give("until \(line)") }
    func run(toInstruction at: Int) { give("to \(at)") }

    private func give(_ command: String) {
        guard let run, !exited, runs == (command == Step.pause.rawValue) else { return }
        runs = true
        run.send(command)
    }

    /// Goes on by itself, a line or an instruction at each beat, until something else is asked for.
    func runSlowly(_ step: Step) {
        guard isStopped else { return }
        slowly = true
        slowStep = step
        give(step.rawValue)
    }

    func hold() { slowly = false }

    private func show(_ new: ExploredState) {
        guard run != nil else { return }
        before = state
        state = new
        runs = false
        if new.ended == true {
            slowly = false
            return
        }
        if new.file == nil, let line = new.line, line <= program.lines.count {
            mark = Mark(lines: line...line, bytes: nil, from: .execution)
        }
        guard slowly else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + pace) { [weak self] in
            guard let self, self.slowly, self.isStopped, self.state?.step == new.step else { return }
            self.give(self.slowStep.rawValue)
        }
    }

    // MARK: Marking

    func pick(line: Int, in pane: Pane = .source) { mark = Mark(lines: line...line, bytes: nil, from: pane) }

    func pick(token: ExploredToken) {
        mark = Mark(lines: token.line...lineNumber(at: token.at + max(token.length - 1, 0)), bytes: token.bytes, from: .tokens)
    }

    /// A node stands for all the source its subtree does.
    func pick(node index: Int, of tree: ExploredTree) {
        guard let words = tree.nodes[index].words else {
            if let lines = tree.nodes[index].lines { mark = Mark(lines: lines, bytes: nil, from: .tree) }
            return
        }
        let first = words.lowerBound, last = words.upperBound
        let end = token(at: last)?.bytes.upperBound ?? last + 1
        mark = Mark(lines: lineNumber(at: first)...lineNumber(at: end - 1), bytes: first..<end, from: .tree)
    }

    func pick(instruction: ExploredInstruction, in pane: Pane) {
        guard instruction.file == nil, let line = instruction.line, line <= program.lines.count else { return }
        mark = Mark(lines: line...line, bytes: nil, from: pane)
    }

    func unmark() { mark = nil }

    func isMarked(_ token: ExploredToken) -> Bool { mark?.covers(line: token.line, bytes: token.bytes) ?? false }

    /// A node with no place of its own, like a block, is marked when all it holds is.
    func isMarked(_ node: ExploredNode) -> Bool {
        guard let mark else { return false }
        if node.line != nil { return mark.covers(line: node.line, bytes: node.at.map { $0..<($0 + 1) }) }
        guard let lines = node.lines, mark.lines.contains(lines.lowerBound), mark.lines.contains(lines.upperBound) else { return false }
        guard let bytes = mark.bytes else { return true }
        return node.words.map { bytes.contains($0.lowerBound) && bytes.contains($0.upperBound) } ?? false
    }

    /// An instruction knows its line, and nothing smaller.
    func isMarked(_ instruction: ExploredInstruction) -> Bool {
        instruction.file == nil && (mark?.covers(line: instruction.line, bytes: mark?.bytes) ?? false)
    }

    func lineNumber(at offset: Int) -> Int {
        var low = 0, high = program.lineStarts.count
        while low < high {
            let middle = (low + high) / 2
            if program.lineStarts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return max(low, 1)
    }

    private func token(at offset: Int) -> ExploredToken? {
        var low = 0, high = program.tokens.count
        while low < high {
            let middle = (low + high) / 2
            if program.tokens[middle].bytes.upperBound <= offset { low = middle + 1 } else { high = middle }
        }
        return low < program.tokens.count && program.tokens[low].bytes.contains(offset) ? program.tokens[low] : nil
    }
}
