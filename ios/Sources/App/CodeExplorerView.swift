// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The Code Explorer: a program's source, tokens, syntax tree and bytecode beside each other.
// Whatever is picked in one is marked in all. SwiftUI only, so the iPad can have it too.

import SwiftUI

private let markColor = Color.accentColor.opacity(0.28)
private let codeFont = Font.system(size: 12, design: .monospaced)

struct CodeExplorerView: View {
    @ObservedObject var model: CodeExplorerModel

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            columns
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
            if model.compiling { ProgressView().controlSize(.small) }
            Spacer()
            Text("\(model.program.tokens.count) tokens, \(model.program.trees.last?.nodes.count ?? 0) nodes, \(model.program.code?.instructions.count ?? 0) instructions")
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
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
    @ViewBuilder let content: (Row) -> Content

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(rows) { row in
                        content(row)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .background(isMarked(row) ? markColor : .clear)
                            .contentShape(Rectangle())
                            .accessibilityAddTraits(isMarked(row) ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
            .onChange(of: model.mark) { mark in
                if let mark, mark.from != pane { show(in: scroll) }
            }
            // A pane or a step just chosen starts at what is marked.
            .onAppear { show(in: scroll) }
        }
        .font(codeFont)
    }

    private func show(in scroll: ScrollViewProxy) {
        // Once the rows are there; an animated scroll to one not made yet can get lost.
        DispatchQueue.main.async {
            if let first = rows.first(where: isMarked) { scroll.scrollTo(first.id, anchor: .center) }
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
        MarkedRows(model: model, pane: .source, rows: lines, isMarked: { model.mark?.lines.contains($0.id) ?? false }) { line in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(line.id))
                    .foregroundColor(.secondary)
                    .frame(minWidth: 28, alignment: .trailing)
                Text(colored(line))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .onTapGesture { model.pick(line: line.id) }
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
        /// The run the VM made one instruction of, and whether this row starts it.
        let run: ExploredRun?
        let starts: Bool
    }

    var body: some View {
        if let code = model.program.code {
            MarkedRows(model: model, pane: pane, rows: rows(of: code), isMarked: { model.isMarked($0.instruction) }) { row in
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
                        Spacer(minLength: 4)
                        Text(place(of: row.instruction))
                            .foregroundColor(.secondary)
                    }
                    .lineLimit(1)
                    .help(help(for: row.instruction))
                }
                .onTapGesture { model.pick(instruction: row.instruction, in: pane) }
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
            return Row(id: instruction.at, instruction: instruction, routine: routines[instruction.at], run: run, starts: starting != nil)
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
