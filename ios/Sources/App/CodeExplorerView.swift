// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The Code Explorer: a program's source, tokens, syntax tree and bytecode beside each other.
// Whatever is picked in one is marked in all. SwiftUI only, so the iPad can have it too.

import SwiftUI

private let markColor = Color.accentColor.opacity(0.28)
private let currentColor = Color.green.opacity(0.35)
private let codeFont = Font.system(size: 12, design: .monospaced)

struct CodeExplorerView: View {
    @ObservedObject var model: CodeExplorerModel
    @StateObject private var appearance = TerminalTabAppearanceSettings(profileID: "explorer")

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if let run = model.run {
                ExecutionControls(model: model)
                Divider()
                split(run)
            } else {
                columns
            }
            if !model.messages.isEmpty {
                Divider()
                ScrollView {
                    Text(model.messages)
                        .font(codeFont)
                        .foregroundColor(model.program.ok ? .secondary : .red)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                }
                .frame(maxHeight: 110)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("Compiler messages")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Picker("Language", selection: Binding(get: { model.language }, set: { $0.map(model.setLanguage) })) {
                if model.language == nil { Text("Pick one").tag(ExploredLanguage?.none) }
                ForEach(ExploredLanguage.allCases) { Text($0.title).tag(Optional($0)) }
            }
            .fixedSize()
            Toggle("Optimize", isOn: $model.optimizes)
                .help("Off compiles with -O0, and the VM then runs the bytecode as it was compiled")
            Button("Compile") { model.compile() }
                .disabled(model.compiling)
                .help("It also compiles by itself when the file is saved")
            Button(model.run == nil ? "Run Step by Step" : "Stop") { model.run == nil ? model.startRun() : model.stopRun() }
                .disabled(model.run == nil && !model.canRun)
            if model.compiling { ProgressView().controlSize(.small) }
            Spacer()
            Text("\(model.program.tokens.count) tokens, \(model.program.trees.last?.nodes.count ?? 0) nodes, \(model.program.code?.instructions.count ?? 0) instructions")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    /// The program's own terminal under the columns.
    @ViewBuilder private func split(_ run: CodeExplorerRun) -> some View {
        let terminal = ShellTerminalView(session: run.session, isActive: !model.exited, topPadding: 0, showsOverlay: false,
                                         tabId: run.session.sessionId, appearanceSettings: appearance)
            .id(run.session.sessionId)
            .accessibilityLabel("The program's terminal")
#if os(macOS)
        VSplitView {
            columns.frame(minHeight: 160, maxHeight: .infinity).layoutPriority(1)
            terminal.frame(minHeight: 60, idealHeight: 150, maxHeight: 400)
        }
#else
        columns
        Divider()
        terminal.frame(height: 160)
#endif
    }

    @ViewBuilder private var columns: some View {
#if os(macOS)
        HSplitView {
            column(.constant(.source), choices: []).frame(minWidth: 220, maxWidth: .infinity)
            column($model.middle, choices: others).frame(minWidth: 260, maxWidth: .infinity)
            column($model.right, choices: others).frame(minWidth: 260, maxWidth: .infinity)
        }
#else
        HStack(spacing: 0) {
            column(.constant(.source), choices: [])
            Divider()
            column($model.middle, choices: others)
            Divider()
            column($model.right, choices: others)
        }
#endif
    }

    private var others: [CodeExplorerModel.Pane] { CodeExplorerModel.Pane.allCases.filter { $0 != .source } }

    private func column(_ pane: Binding<CodeExplorerModel.Pane>, choices: [CodeExplorerModel.Pane]) -> some View {
        VStack(spacing: 0) {
            HStack {
                if choices.isEmpty {
                    Text(pane.wrappedValue.title).font(.headline)
                } else {
                    Picker("Show", selection: pane) {
                        ForEach(choices) { Text($0.title).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Spacer()
            }
            .frame(height: 24)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            Divider()
            switch pane.wrappedValue {
            case .source: SourcePane(model: model)
            case .tokens: TokensPane(model: model)
            case .tree: TreePane(model: model)
            case .bytecode, .loaded: BytecodePane(model: model, pane: pane.wrappedValue).id(pane.wrappedValue)
            case .data: DataPane(model: model)
            case .execution: ExecutionPane(model: model)
            }
        }
    }
}

/// Rows that scroll to the first marked one when the mark was made in another pane.
private struct MarkedRows<Row: Identifiable, Content: View>: View where Row.ID == Int {
    @ObservedObject var model: CodeExplorerModel
    let pane: CodeExplorerModel.Pane
    let rows: [Row]
    let isMarked: (Row) -> Bool
    /// Where the running program is.
    var current: Int?
    @ViewBuilder let content: (Row) -> Content

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        content(row)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .background(row.id == current ? currentColor : isMarked(row) ? markColor : .clear)
                            .contentShape(Rectangle())
                            .accessibilityAddTraits(isMarked(row) ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
            .onChange(of: model.mark) { mark in
                if let mark, mark.from != pane { show(in: scroll) }
            }
            .onChange(of: current) { current in
                if current != nil { show(in: scroll) }
            }
            // A pane or a step just chosen starts at what is marked.
            .onAppear { show(in: scroll) }
        }
        .font(codeFont)
    }

    private func show(in scroll: ScrollViewProxy) {
        // Once the rows are there; an animated scroll to one not made yet can get lost.
        DispatchQueue.main.async {
            if let id = current ?? rows.first(where: isMarked)?.id { scroll.scrollTo(id, anchor: .center) }
        }
    }
}

// MARK: Source

private struct SourcePane: View {
    @ObservedObject var model: CodeExplorerModel

    private struct Line: Identifiable {
        let id: Int
        let text: Substring
        let start: Int
        let tokens: ArraySlice<ExploredToken>
    }

    var body: some View {
        MarkedRows(model: model, pane: .source, rows: lines, isMarked: { model.mark?.lines.contains($0.id) ?? false },
                   current: model.state?.file == nil ? model.state?.line : nil) { line in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(line.id))
                    .foregroundColor(.secondary)
                    .frame(minWidth: 28, alignment: .trailing)
                Text(colored(line))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .onTapGesture { model.pick(line: line.id) }
            .contextMenu {
                Button("Run to Line \(line.id)") { model.run(toLine: line.id) }.disabled(!model.isStopped)
            }
        }
    }

    private var lines: [Line] {
        let program = model.program
        var next = 0
        return program.lines.indices.map { index in
            let end = program.lineStarts[index] + program.lines[index].utf8.count
            while next < program.tokens.count, program.tokens[next].bytes.upperBound <= program.lineStarts[index] { next += 1 }
            var last = next
            while last < program.tokens.count, program.tokens[last].at < end { last += 1 }
            return Line(id: index + 1, text: program.lines[index], start: program.lineStarts[index], tokens: program.tokens[next..<last])
        }
    }

    /// What the lexer makes of the line: anything it passes over is a comment or space.
    private func colored(_ line: Line) -> AttributedString {
        var out = AttributedString()
        let bytes = line.text.utf8
        func add(_ from: Int, _ to: Int, _ color: Color) {
            guard from < to else { return }
            var piece = AttributedString(Substring(bytes[bytes.index(bytes.startIndex, offsetBy: from)..<bytes.index(bytes.startIndex, offsetBy: to)]))
            piece.foregroundColor = color
            if let marked = model.mark?.bytes, marked.overlaps((line.start + from)..<(line.start + to)) { piece.backgroundColor = markColor }
            out += piece
        }
        var done = 0
        for token in line.tokens {
            let from = max(token.at - line.start, done), to = min(token.bytes.upperBound - line.start, bytes.count)
            add(done, from, .secondary)
            add(from, to, token.color)
            done = max(done, to)
        }
        add(done, bytes.count, .secondary)
        return out.characters.isEmpty ? AttributedString(" ") : out
    }
}

private extension ExploredToken {
    var color: Color {
        guard let first = text.unicodeScalars.first else { return .primary }
        switch first {
        case "'", "\"", "#": return .red
        case "0"..."9", "$": return .blue
        case "A"..."Z", "a"..."z", "_": return kind == "IDENTIFIER" ? .primary : .purple
        default: return .primary
        }
    }
}

// MARK: Tokens

private struct TokensPane: View {
    @ObservedObject var model: CodeExplorerModel

    private struct Row: Identifiable {
        let id: Int
        let token: ExploredToken
    }

    var body: some View {
        MarkedRows(model: model, pane: .tokens, rows: model.program.tokens.enumerated().map { Row(id: $0.offset, token: $0.element) },
                   isMarked: { model.isMarked($0.token) }) { row in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(row.token.line):\(row.token.column)")
                    .foregroundColor(.secondary)
                    .frame(width: 56, alignment: .trailing)
                Text(row.token.text)
                    .foregroundColor(row.token.color)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(row.token.kind)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .onTapGesture { model.pick(token: row.token) }
        }
    }
}

// MARK: Syntax tree

private struct TreePane: View {
    @ObservedObject var model: CodeExplorerModel
    @State private var folded: Set<Int> = []

    private struct Row: Identifiable {
        let id: Int
        let node: ExploredNode
    }

    private var tree: ExploredTree? { model.program.trees.first { $0.stage == model.stage } ?? model.program.trees.first }

    var body: some View {
        if let tree {
            VStack(spacing: 0) {
                HStack {
                    ViewThatFits(in: .horizontal) {
                        steps(tree).pickerStyle(.segmented)
                        steps(tree).pickerStyle(.menu)
                    }
                    Toggle("Draw", isOn: $model.drawn)
                        .toggleStyle(.button)
                        .help("Draws the part of the tree that is marked")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                Divider()
                if model.drawn {
                    DrawnTree(model: model, tree: tree, top: top(of: tree))
                } else {
                    outline(tree).id(tree.stage)
                }
            }
        } else {
            Nothing(text: "No tree: the program doesn't parse.")
        }
    }

    private func steps(_ tree: ExploredTree) -> some View {
        Picker("Step", selection: Binding(get: { tree.stage }, set: { model.stage = $0; folded = [] })) {
            ForEach(model.program.trees, id: \.stage) { Text($0.title).tag($0.stage) }
        }
        .labelsHidden()
        .fixedSize()
    }

    private func outline(_ tree: ExploredTree) -> some View {
        MarkedRows(model: model, pane: .tree, rows: rows(of: tree), isMarked: { model.isMarked($0.node) }) { row in
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: folded.contains(row.id) ? "chevron.right" : "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundColor(.secondary)
                    .opacity(row.node.end > row.id + 1 ? 1 : 0)
                    .frame(width: 12)
                    .onTapGesture { if folded.remove(row.id) == nil { folded.insert(row.id) } }
                    .accessibilityLabel(folded.contains(row.id) ? "Unfold" : "Fold")
                if let role = row.node.role {
                    Text(role + ":").foregroundColor(.secondary)
                }
                Text(row.node.node)
                if let text = row.node.text {
                    Text(text).foregroundColor(.blue)
                }
                if let type = row.node.type {
                    Text(type).foregroundColor(row.node.change == .typed ? .orange : .green)
                }
                switch row.node.change {
                case .new: Text("new").foregroundColor(.orange)
                case .was(let old): Text("was \(old)").foregroundColor(.orange)
                case .typed, nil: EmptyView()
                }
            }
            .lineLimit(1)
            .padding(.leading, CGFloat(min(row.node.depth, 40)) * 10)
            .onTapGesture { model.pick(node: row.id, of: tree) }
        }
    }

    private func rows(of tree: ExploredTree) -> [Row] {
        guard !folded.isEmpty else { return tree.nodes.indices.map { Row(id: $0, node: tree.nodes[$0]) } }
        var rows: [Row] = []
        var index = 0
        while index < tree.nodes.count {
            rows.append(Row(id: index, node: tree.nodes[index]))
            index = folded.contains(index) ? tree.nodes[index].end : index + 1
        }
        return rows
    }

    /// The smallest part of the tree with everything marked in it.
    private func top(of tree: ExploredTree) -> Int {
        let marked = tree.nodes.indices.filter { model.isMarked(tree.nodes[$0]) }
        guard var top = marked.first, let last = marked.last else { return 0 }
        while tree.nodes[top].end <= last, let above = tree.parent(of: top) { top = above }
        return top
    }
}

private struct DrawnTree: View {
    @ObservedObject var model: CodeExplorerModel
    let tree: ExploredTree
    let top: Int
    private static let limit = 400
    private static let rowHeight: CGFloat = 46

    private struct Box {
        let index: Int
        var center: CGPoint
        let width: CGFloat
        let parent: Int?

        var frame: CGRect { CGRect(x: center.x - width / 2, y: center.y - 14, width: width, height: 28) }
    }

    var body: some View {
        if tree.nodes[top].end - top > Self.limit {
            Nothing(text: "Pick a line, a token or a node to draw its part of the tree.")
        } else {
            let boxes = layOut()
            let width = (boxes.map(\.frame.maxX).max() ?? 0) + 12
            let height = (boxes.map(\.frame.maxY).max() ?? 0) + 12
            ScrollView([.horizontal, .vertical]) {
                Canvas { context, _ in
                    for box in boxes {
                        guard let parent = box.parent else { continue }
                        var line = Path()
                        line.move(to: CGPoint(x: boxes[parent].center.x, y: boxes[parent].frame.maxY))
                        line.addLine(to: CGPoint(x: box.center.x, y: box.frame.minY))
                        context.stroke(line, with: .color(.secondary))
                    }
                    for box in boxes {
                        let node = tree.nodes[box.index]
                        let shape = Path(roundedRect: box.frame, cornerRadius: 6)
                        context.fill(shape, with: .color(model.isMarked(node) ? markColor : Color.secondary.opacity(0.12)))
                        context.stroke(shape, with: .color(node.change == nil ? .secondary : .orange))
                        if let text = node.text {
                            context.draw(Text(text).font(.system(size: 11, design: .monospaced)), at: CGPoint(x: box.center.x, y: box.center.y - 6))
                            context.draw(Text(node.node).font(.system(size: 8)).foregroundColor(.secondary), at: CGPoint(x: box.center.x, y: box.center.y + 7))
                        } else {
                            context.draw(Text(node.node).font(.system(size: 10)).foregroundColor(.secondary), at: box.center)
                        }
                    }
                }
                .frame(width: width, height: height)
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { tap in
                    if let box = boxes.first(where: { $0.frame.contains(tap.location) }) { model.pick(node: box.index, of: tree) }
                })
                .accessibilityElement()
                .accessibilityLabel("Drawing of \(boxes.count) nodes under \(tree.nodes[top].label)")
            }
        }
    }

    /// Each node over the middle of its children, no box touching another.
    private func layOut() -> [Box] {
        var boxes: [Box] = []
        var path: [Int] = [] // the boxes from the top to the one before this
        for index in top..<tree.nodes[top].end {
            let node = tree.nodes[index]
            path.removeAll { tree.nodes[boxes[$0].index].depth >= node.depth }
            let letters = max(CGFloat(min(node.text?.count ?? 0, 60)) * 6.8, CGFloat(node.node.count) * 6.4)
            boxes.append(Box(index: index, center: CGPoint(x: 0, y: CGFloat(node.depth - tree.nodes[top].depth) * Self.rowHeight + 26),
                             width: letters + 14, parent: path.last))
            path.append(boxes.count - 1)
        }
        // The room each subtree takes, from the last box back: children come after their parent.
        var room = boxes.map { $0.width + 10 }
        var inside = [CGFloat](repeating: 0, count: boxes.count)
        for index in boxes.indices.reversed() {
            room[index] = max(room[index], inside[index])
            if let parent = boxes[index].parent { inside[parent] += room[index] }
        }
        var next = boxes.indices.map { _ in CGFloat(0) }
        for index in boxes.indices {
            let left: CGFloat
            if let parent = boxes[index].parent {
                left = next[parent]
                next[parent] += room[index]
            } else {
                left = 6
            }
            next[index] = left + (room[index] - inside[index]) / 2
            boxes[index].center.x = left + room[index] / 2
        }
        return boxes
    }
}

// MARK: Bytecode

private struct BytecodePane: View {
    @ObservedObject var model: CodeExplorerModel
    let pane: CodeExplorerModel.Pane

    private struct Row: Identifiable {
        let id: Int
        let instruction: ExploredInstruction
        let routine: String?
        /// The variable it uses, where the bytecode has only a slot.
        let local: String?
        /// The run the VM made one instruction of, and whether this row starts it.
        let run: ExploredRun?
        let starts: Bool
    }

    var body: some View {
        if let code = model.program.code {
            MarkedRows(model: model, pane: pane, rows: rows(of: code), isMarked: { model.isMarked($0.instruction) }, current: model.state?.at) { row in
                VStack(alignment: .leading, spacing: 0) {
                    if let routine = row.routine {
                        Text(routine)
                            .bold()
                            .padding(.top, 8)
                    }
                    if row.starts, let run = row.run {
                        Text("\(run.op)  for the next \(count(run, in: code))")
                            .foregroundColor(.orange)
                            .lineLimit(1)
                            .padding(.leading, 56)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(String(format: "%04d", row.instruction.at))
                            .foregroundColor(.secondary)
                            .frame(width: 48, alignment: .trailing)
                        Text(row.instruction.op)
                            .foregroundColor(row.run == nil ? .primary : .orange)
                        Text(row.instruction.operands ?? "")
                            .foregroundColor(.blue)
                        if let local = row.local {
                            Text(local).foregroundColor(.green)
                        }
                        Spacer(minLength: 4)
                        Text(place(of: row.instruction))
                            .foregroundColor(.secondary)
                    }
                    .lineLimit(1)
                    .help(help(for: row.instruction))
                }
                .onTapGesture { model.pick(instruction: row.instruction, in: pane) }
                .contextMenu {
                    Button("Run to This Instruction") { model.run(toInstruction: row.id) }.disabled(!model.isStopped)
                }
            }
        } else {
            Nothing(text: "No bytecode: the program doesn't compile.")
        }
    }

    private func rows(of code: ExploredCode) -> [Row] {
        let routines = Dictionary(code.routines.map { ($0.at, $0.name) }) { first, _ in first }
        var run: ExploredRun?
        return code.instructions.map { instruction in
            if let last = run, instruction.at >= last.at + last.length { run = nil }
            let starting = pane == .loaded ? model.program.fused[instruction.at] : nil
            if let starting { run = starting }
            return Row(id: instruction.at, instruction: instruction, routine: routines[instruction.at], local: code.local(of: instruction), run: run, starts: starting != nil)
        }
    }

    private func count(_ run: ExploredRun, in code: ExploredCode) -> Int {
        code.instructions.filter { $0.at >= run.at && $0.at < run.at + run.length }.count
    }

    private func place(of instruction: ExploredInstruction) -> String {
        guard let line = instruction.line else { return "" }
        return instruction.file.map { "\(($0 as NSString).lastPathComponent):\(line)" } ?? "\(line)"
    }

    private func help(for instruction: ExploredInstruction) -> String {
        "Bytes " + stride(from: 0, to: instruction.bytes.count, by: 2).map {
            let start = instruction.bytes.index(instruction.bytes.startIndex, offsetBy: $0)
            return String(instruction.bytes[start...].prefix(2))
        }.joined(separator: " ")
    }
}

private struct DataPane: View {
    @ObservedObject var model: CodeExplorerModel

    var body: some View {
        if let code = model.program.code {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    Text("Constants").bold()
                    ForEach(code.constants.indices, id: \.self) { index in
                        row(index, code.constants[index].shown, code.constants[index].type)
                    }
                    Text("Globals").bold().padding(.top, 10)
                    ForEach(code.globals.indices.map { -1 - $0 }, id: \.self) { id in // not a constant's
                        row(-1 - id, code.globals[-1 - id], "slot")
                    }
                }
                .padding(8)
            }
            .font(codeFont)
        } else {
            Nothing(text: "No bytecode: the program doesn't compile.")
        }
    }

    private func row(_ index: Int, _ text: String, _ kind: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(String(index)).foregroundColor(.secondary).frame(width: 36, alignment: .trailing)
            Text(text).foregroundColor(.blue).lineLimit(2)
            Spacer(minLength: 8)
            Text(kind).foregroundColor(.secondary)
        }
    }
}

// MARK: Execution

private struct ExecutionControls: View {
    @ObservedObject var model: CodeExplorerModel

    var body: some View {
        HStack(spacing: 8) {
            Group {
                Button("Step") { model.step(.instruction) }.help("Run one instruction")
                Button("Line") { model.step(.line) }.help("Run to another line, into the routines it calls")
                Button("Over") { model.step(.over) }.help("Run to another line, without stopping in the routines it calls")
                Button("Out") { model.step(.out) }.help("Run until this routine returns")
            }
            .disabled(!model.isStopped || model.slowly)
            Divider().frame(height: 16)
            if model.runs && !model.slowly {
                Button("Pause") { model.step(.pause) }.disabled(model.exited)
            } else {
                Button("Run") { model.step(.run) }.disabled(!model.isStopped || model.slowly).help("Run to the end")
            }
            if model.slowly {
                Button("Hold") { model.hold() }.help("Stop where it is")
            } else {
                Menu("Slowly") {
                    Button("By Line") { model.runSlowly(.line) }
                    Button("By Instruction") { model.runSlowly(.instruction) }
                }
                .fixedSize()
                .disabled(!model.isStopped)
            }
            Slider(value: Binding(get: { 1.55 - model.pace }, set: { model.pace = 1.55 - $0 }), in: 0.05...1.5)
                .frame(width: 110)
                .help("How fast it goes slowly")
                .accessibilityLabel("Speed")
            Spacer()
            Text(status)
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }

    private var status: String {
        let steps = model.state.map { "\($0.step) instruction\($0.step == 1 ? "" : "s") run" }
        if model.exited { return ["Ended", steps].compactMap { $0 }.joined(separator: ", ") }
        return steps ?? "Starting"
    }
}

/// What the VM holds, the routine it is in first, and what the last step changed in orange.
private struct ExecutionPane: View {
    @ObservedObject var model: CodeExplorerModel

    private struct Row: Identifiable {
        enum Kind { case title, value }
        let id: String
        let kind: Kind
        let name: String
        var value = ""
        var type = ""
        var changed = false
    }

    var body: some View {
        if let state = model.state {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(rows(state)) { row in
                        if row.kind == .title {
                            Text(row.name).bold().padding(.top, 6)
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(row.name).foregroundColor(.secondary).frame(minWidth: 70, alignment: .trailing)
                                Text(row.value.isEmpty ? "nothing yet" : row.value)
                                    .foregroundColor(row.changed ? .orange : row.value.isEmpty ? .secondary : .blue)
                                    .lineLimit(4)
                                    .textSelection(.enabled)
                                Spacer(minLength: 8)
                                Text(row.type).foregroundColor(.green).lineLimit(1)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .padding(8)
            }
            .font(codeFont)
        } else {
            Nothing(text: model.exited ? "The program ended before its first instruction." : "Run the program step by step to see what the VM holds.")
        }
    }

    private func rows(_ state: ExploredState) -> [Row] {
        var rows: [Row] = []
        let frames = state.frames ?? []
        for index in frames.indices.reversed() {
            let frame = frames[index]
            // The same call as at the stop before, as far as the frames say.
            let old = model.before?.frames.flatMap { $0.indices.contains(index) && $0[index].routine == frame.routine ? $0[index] : nil }
            let place = frame.line.map { ", line \($0)" } ?? ""
            rows.append(Row(id: "f\(index)", kind: .title, name: (index == 0 ? "Main program" : frame.name) + place))
            for local in frame.locals {
                let was = old?.locals.first { $0.slot == local.slot }
                rows.append(Row(id: "f\(index)l\(local.slot ?? 0)", kind: .value, name: local.name ?? "", value: local.value, type: local.type,
                                changed: model.before != nil && was != local))
            }
            for (position, value) in frame.stack.enumerated().reversed() {
                let same = old.map { $0.stack.indices.contains(position) && $0.stack[position] == value } ?? false
                rows.append(Row(id: "f\(index)s\(position)", kind: .value, name: position == frame.stack.count - 1 ? "stack top" : "stack",
                                value: value.value, type: value.type, changed: model.before != nil && !same))
            }
        }
        rows.append(Row(id: "g", kind: .title, name: state.ended == true ? "Globals at the end" : "Globals"))
        for global in state.globals {
            let was = model.before?.globals.first { $0.slot == global.slot }
            rows.append(Row(id: "g\(global.slot ?? 0)", kind: .value, name: global.name ?? "", value: global.value, type: global.type,
                            changed: model.before != nil && was != global))
        }
        return rows
    }
}

private struct Nothing: View {
    let text: String

    var body: some View {
        Text(text)
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
