import SwiftUI

// The window: the outline on the left, the selected item's text on the right.
// Parts run down the page with a hairline between them, and their items run to the right.
// One red thread goes from the part to the selected item.

private enum Layout {
    /// Width of an item's title column, and the space between columns.
    static let column: CGFloat = 172
    static let gutter: CGFloat = 24
    /// The dot hangs in this margin, left of the title.
    static let margin: CGFloat = 12
    /// Where the window's left edge of text sits.
    static let edge: CGFloat = 36
    static let top: CGFloat = 46
}

struct DocWindow: View {
    @ObservedObject var doc: Doc
    let title: String
    @Environment(\.undoManager) private var undo

    var body: some View {
        HSplitView {
            OutlinePane(doc: doc, title: title)
                .frame(minWidth: 380, maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(Theme.body))
            if doc.showText {
                TextPane(doc: doc)
                    .frame(minWidth: 340, idealWidth: 560, maxWidth: 900, maxHeight: .infinity)
                    .background(Color(Theme.page))
            }
        }
        .ignoresSafeArea()
        .frame(minWidth: 760, minHeight: 440)
        .sheet(isPresented: $doc.help) { Shortcuts() }
        .focusedSceneObject(doc)
        .onChange(of: undo, initial: true) { doc.undo = undo }
    }
}

// MARK: Outline

private struct OutlinePane: View {
    @ObservedObject var doc: Doc
    let title: String
    @FocusState private var findFocused: Bool
    @Environment(\.undoManager) private var undo

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if doc.searching {
                    TextField("Search titles and text", text: $doc.query)
                        .textFieldStyle(.plain)
                        .font(.sans(26))
                        .focused($findFocused)
                        .onAppear { findFocused = true }
                        .onSubmit { doc.focusTree += 1 }
                        .onExitCommand { doc.search(false) }
                } else {
                    Text(title).font(.sans(26, .bold)).foregroundStyle(Color(Theme.ink)).lineLimit(1)
                }
            }
            .frame(height: 32, alignment: .leading)
            .padding(.top, Layout.top + 18)
            .padding(.horizontal, Layout.edge)
            .padding(.bottom, 12)

            GeometryReader { g in
                ScrollView([.horizontal, .vertical]) {
                    Tree(doc: doc, width: g.size.width)
                        .frame(minWidth: g.size.width, minHeight: g.size.height, alignment: .topLeading)
                }
                .scrollIndicators(.automatic)
            }

            footer
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            status
            Spacer(minLength: 8)
            Key("Shortcuts", "⌘/") { doc.help = true }
            Key("Search", "⌘F") { doc.search(true) }
            Key("New", "↩") { doc.add(undo) }
            if !doc.showText { Key("Show text", "⌘T") { doc.showText = true } }
        }
        .padding(.leading, Layout.edge)
        .padding(.trailing, 16)
        .frame(height: 56)
    }

    @ViewBuilder private var status: some View {
        if !doc.query.isEmpty {
            Text("\(doc.shown.all.count) found").soft()
        } else if !doc.note.isEmpty {
            HStack(spacing: 6) {
                Text(doc.note + ".").soft().lineLimit(1).truncationMode(.tail)
                let undoing = doc.note.hasPrefix("Undid")
                Button(undoing ? "Redo" : "Undo") { undoing ? undo?.redo() : undo?.undo() }
                    .buttonStyle(.plain).font(.sans(13)).foregroundStyle(Color(Theme.ink))
            }
        } else {
            let items = doc.root.all
            Text("\(count(items.count, "item")), \(count(items.reduce(0) { $0 + $1.words }, "word"))").soft().lineLimit(1)
        }
    }
}

private func count(_ n: Int, _ word: String) -> String { "\(n.formatted()) \(word)\(n == 1 ? "" : "s")" }

private struct Tree: View {
    @ObservedObject var doc: Doc
    let width: CGFloat
    @State private var frames: [UUID: CGRect] = [:]
    @State private var dots: [UUID: CGRect] = [:]
    @FocusState private var focused: Bool
    @Environment(\.undoManager) private var undo

    var body: some View {
        let shown = doc.shown
        VStack(alignment: .leading, spacing: 0) {
            if doc.root.kids.isEmpty {
                Text("Type to write the first item, or paste a list or a Markdown file.")
                    .soft(15).padding(.leading, Layout.edge).frame(maxWidth: 420, alignment: .leading)
            }
            ForEach(Array(shown.kids.enumerated()), id: \.element.id) { i, part in
                NodeView(doc: doc, node: part, depth: 1)
                    .padding(.top, i == 0 ? 4 : 15)
                    .padding(.bottom, 15)
                    .padding(.leading, Layout.edge - Layout.margin)
                    .padding(.trailing, 40)
                    .overlay(alignment: .topLeading) {
                        if i > 0 { Rectangle().fill(Color(Theme.edge)).frame(width: max(0, width - Layout.edge), height: 1).offset(x: Layout.edge) }
                    }
            }
        }
        .coordinateSpace(.named("tree"))
        .onPreferenceChange(Frames.self) { v in MainActor.assumeIsolated { frames = v } }
        .onPreferenceChange(Dots.self) { v in MainActor.assumeIsolated { dots = v } }
        .overlay { Thread(doc: doc, frames: frames, dots: dots).allowsHitTesting(false) }
        .contentShape(Rectangle())
        .onTapGesture { doc.editing = false; focused = true }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(phases: .down, action: key)
        .onCopyCommand { doc.copied.map { [NSItemProvider(object: $0 as NSString)] } ?? [] }
        .onCutCommand {
            defer { doc.delete(undo) }
            return doc.copied.map { [NSItemProvider(object: $0 as NSString)] } ?? []
        }
        .onPasteCommand(of: [.plainText]) { providers in
            load(providers) { doc.paste($0, undo) }
        }
        .onDrop(of: [.plainText], delegate: Dropper(doc: doc, frames: frames, undo: undo))
        .onChange(of: doc.focusTree, initial: true) { focused = true }
    }

    private func key(_ k: KeyPress) -> KeyPress.Result {
        // Keys typed into a title reach the outline too. The title field keeps them.
        guard !doc.editing else { return .ignored }
        let opt = k.modifiers.contains(.option)
        guard !k.modifiers.contains(.command) || k.key == .return else { return .ignored }
        switch k.key {
        case .upArrow: opt ? doc.move(-1, undo) : doc.go(.up)
        case .downArrow: opt ? doc.move(1, undo) : doc.go(.down)
        case .leftArrow: opt ? doc.outdent(undo) : doc.go(.left)
        case .rightArrow: opt ? doc.indent(undo) : doc.go(.right)
        case .return:
            if k.modifiers.contains(.command) { doc.showText = true; doc.focusText += 1 } else { doc.add(undo) }
        case .tab: k.modifiers.contains(.shift) ? doc.outdent(undo) : doc.indent(undo)
        case .space: doc.fold()
        case .delete, .deleteForward: doc.delete(undo)
        case .escape:
            guard doc.searching else { return .ignored }
            doc.search(false)
        default:
            // Shift-Tab arrives as its own character.
            if k.characters == "\u{19}" { doc.outdent(undo); return .handled }
            // Typing starts a new item, or adds to the selected one.
            guard let c = k.characters.first, !c.isNewline, c.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }), !opt else { return .ignored }
            if let item = doc.selected {
                doc.edit(item.id, title: item.title + k.characters, undo)
            } else {
                doc.add(undo)
                if let id = doc.sel { doc.edit(id, title: k.characters, undo) }
            }
            doc.editing = true
        }
        return .handled
    }
}

private struct Frames: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) { value.merge(nextValue()) { $1 } }
}

private struct Dots: PreferenceKey {
    static let defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) { value.merge(nextValue()) { $1 } }
}

private struct NodeView: View {
    @ObservedObject var doc: Doc
    let node: Node
    let depth: Int

    var body: some View {
        HStack(alignment: .top, spacing: Layout.gutter) {
            Row(doc: doc, node: node, depth: depth)
            if !node.kids.isEmpty, !doc.folded.contains(node.id) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(node.kids) { NodeView(doc: doc, node: $0, depth: depth + 1) }
                }
            }
        }
        // A branch takes some room below it, so the next item starts a new group.
        .padding(.bottom, depth > 1 && !node.kids.isEmpty ? 10 : 0)
    }
}

private struct Row: View {
    @ObservedObject var doc: Doc
    let node: Node
    let depth: Int
    @FocusState private var focused: Bool
    @Environment(\.undoManager) private var undo

    private var size: CGFloat { depth == 1 ? 19 : 15 }
    private var selected: Bool { doc.sel == node.id }
    private var editing: Bool { selected && doc.editing }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Circle()
                .fill(dot)
                .frame(width: 5, height: 5)
                .alignmentGuide(.firstTextBaseline) { [cap = Theme.sans(size).capHeight, drop = Sans.sans(size).drop] in $0.height / 2 + cap / 2 - drop }
                .background(GeometryReader { g in Color.clear.preference(key: Dots.self, value: [node.id: g.frame(in: .named("tree"))]) })
                .frame(width: Layout.margin, alignment: .leading)
            title
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .frame(width: Layout.column, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color(Theme.sel) : .clear))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(dropInside ? Color(Theme.soft) : .clear, lineWidth: 1))
                .overlay(alignment: doc.target?.place == .before ? .top : .bottom) {
                    if doc.target?.id == node.id, doc.target?.place != .inside {
                        Rectangle().fill(Color(Theme.ink)).frame(height: 2).offset(y: doc.target?.place == .before ? -2 : 2)
                    }
                }
                .background(GeometryReader { g in Color.clear.preference(key: Frames.self, value: [node.id: g.frame(in: .named("tree"))]) })
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if selected { doc.editing = true } else { doc.editing = false; doc.sel = node.id }
        }
        .onDrag {
            doc.dragging = node.id
            return NSItemProvider(object: Outline.markdown(Node(title: "", kids: [node])) as NSString)
        }
    }

    private var dropInside: Bool { doc.target == Doc.Target(id: node.id, place: .inside) }

    private var dot: Color {
        if doc.chain.contains(node.id) { return Color(Theme.thread) }
        return node.text.isEmpty ? .clear : Color(Theme.mark)
    }

    @ViewBuilder private var title: some View {
        if editing {
            TextField("", text: Binding(get: { node.title }, set: { doc.edit(node.id, title: $0, undo) }), axis: .horizontal)
                .textFieldStyle(.plain)
                .font(.sans(size))
                .foregroundStyle(Color(Theme.ink))
                .focused($focused)
                .onAppear {
                    focused = true
                    // A focused field selects its text. Put the caret at the end instead, so typing adds to the title.
                    DispatchQueue.main.async { (NSApp.keyWindow?.firstResponder as? NSTextView)?.moveToEndOfDocument(nil) }
                }
                .onChange(of: focused) { if !focused { doc.editing = false } }
                .onSubmit { doc.editing = false; doc.add(undo) }
                .onExitCommand { doc.editing = false; doc.focusTree += 1 }
                .onKeyPress(keys: [.upArrow, .downArrow, .tab]) { k in
                    doc.editing = false
                    doc.focusTree += 1
                    switch k.key {
                    case .upArrow: doc.go(.up)
                    case .downArrow: doc.go(.down)
                    default: k.modifiers.contains(.shift) ? doc.outdent(undo) : doc.indent(undo)
                    }
                    return .handled
                }
        } else {
            Text(styled).font(.sans(size)).foregroundStyle(Color(Theme.ink)).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Bold, italics and code in a title show as such.
    private var styled: AttributedString {
        (try? AttributedString(markdown: node.title)) ?? AttributedString(node.title)
    }
}

/// The red thread from the part to the selected item, through every item between.
private struct Thread: View {
    @ObservedObject var doc: Doc
    let frames: [UUID: CGRect]
    let dots: [UUID: CGRect]

    var body: some View {
        let ids = doc.chain
        Path { p in
            for (a, b) in zip(ids, ids.dropFirst()) {
                guard let fa = frames[a], let da = dots[a], let db = dots[b] else { continue }
                let y0 = da.midY, y1 = db.midY, x0 = fa.minX + 6 + width(a), x1 = db.midX
                let mx = db.minX - 10, r = min(7, abs(y1 - y0) / 2)
                p.move(to: CGPoint(x: x0 + 6, y: y0))
                if abs(y1 - y0) < 1 {
                    p.addLine(to: CGPoint(x: x1, y: y1))
                    continue
                }
                p.addLine(to: CGPoint(x: mx - r, y: y0))
                p.addQuadCurve(to: CGPoint(x: mx, y: y0 + r), control: CGPoint(x: mx, y: y0))
                p.addLine(to: CGPoint(x: mx, y: y1 - r))
                p.addQuadCurve(to: CGPoint(x: mx + r, y: y1), control: CGPoint(x: mx, y: y1))
                p.addLine(to: CGPoint(x: x1, y: y1))
            }
        }
        .stroke(Color(Theme.thread), lineWidth: 1.25)
    }

    /// How far the first line of a title runs, so the thread starts where its words end.
    private func width(_ id: UUID) -> CGFloat {
        guard let p = doc.root.path(to: id) else { return 0 }
        let size: CGFloat = p.count == 1 ? 19 : 15
        let w = (doc.root[p].title as NSString).size(withAttributes: [.font: Theme.sans(size)]).width
        return min(w, Layout.column - 12)
    }
}

/// Where a dragged item would land. The top third of a row puts it above,
/// the bottom third below, and the middle inside.
private struct Dropper: DropDelegate {
    let doc: Doc
    let frames: [UUID: CGRect]
    let undo: UndoManager?

    func dropUpdated(info: DropInfo) -> DropProposal? {
        doc.target = target(info.location)
        return DropProposal(operation: doc.dragging == nil ? .copy : .move)
    }

    func dropExited(info: DropInfo) { doc.target = nil }

    func performDrop(info: DropInfo) -> Bool {
        defer { doc.target = nil; doc.dragging = nil }
        let t = target(info.location)
        if let id = doc.dragging {
            if let t { doc.place(id, t, undo) }
            return t != nil
        }
        // Text from another app, such as a note from nv, comes in as items.
        load(info.itemProviders(for: [.plainText])) { [doc, undo] in doc.paste($0, at: t, undo) }
        return true
    }

    private func target(_ p: CGPoint) -> Doc.Target? {
        let inside = doc.dragging.flatMap { id in doc.root.path(to: id).map { doc.root[$0].all.map(\.id) + [id] } } ?? []
        let rows = frames.filter { !inside.contains($0.key) && p.x >= $0.value.minX - Layout.margin && p.x < $0.value.maxX + Layout.gutter }
        guard let (id, f) = rows.min(by: { distance(p.y, $0.value) < distance(p.y, $1.value) }), distance(p.y, f) < 40 else { return nil }
        let at = (p.y - f.minY) / f.height
        return Doc.Target(id: id, place: at < 0.3 ? .before : at > 0.7 ? .after : .inside)
    }

    private func distance(_ y: CGFloat, _ f: CGRect) -> CGFloat { y < f.minY ? f.minY - y : y > f.maxY ? y - f.maxY : 0 }
}

/// Reads the first plain text the providers hold, on the main thread.
private func load(_ providers: [NSItemProvider], _ done: @escaping @MainActor (String) -> Void) {
    guard let p = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return }
    _ = p.loadObject(ofClass: NSString.self) { s, _ in
        guard let s = s as? String else { return }
        Task { @MainActor in done(s) }
    }
}

// MARK: Text

private struct TextPane: View {
    @ObservedObject var doc: Doc
    @Environment(\.undoManager) private var undo

    var body: some View {
        let item = doc.selected
        VStack(alignment: .leading, spacing: 0) {
            Text(crumb).soft().lineLimit(1).frame(height: 18, alignment: .leading)
            Text(item.map { $0.title.isEmpty ? "New item" : $0.title } ?? "")
                .font(.sans(22, .bold)).foregroundStyle(Color(Theme.ink))
                .padding(.top, 4)
                .onTapGesture { if item != nil { doc.editing = true } }
            TextEditor(doc: doc)
                .padding(.leading, -TextView.leading)
                .padding(.top, 2)
            HStack {
                if let item { Text(words(item)).soft() }
                Spacer()
                Key("Hide text", "⌘T") { doc.showText = false }
            }
            .frame(height: 56)
        }
        .padding(.top, Layout.top)
        .padding(.leading, 28)
        .padding(.trailing, 16)
    }

    private var crumb: String {
        let ids = doc.chain.dropLast()
        return ids.compactMap { id in doc.root.path(to: id).map { doc.root[$0].title } }.joined(separator: " › ")
    }

    private func words(_ n: Node) -> String {
        let all = n.all.reduce(n.words) { $0 + $1.words }
        return count(n.words, "word") + (all > n.words ? ", \(all.formatted()) with everything inside" : "")
    }
}

// MARK: Controls

/// A footer button, as in Dodo and nv. Its shortcut lives in the tooltip.
struct Key: View {
    let title: String, shortcut: String, action: () -> Void

    init(_ title: String, _ shortcut: String, action: @escaping () -> Void) {
        self.title = title
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button(action: action) { Text(title).ink() }
            .buttonStyle(Style())
            .focusEffectDisabled()
            .help(shortcut)
    }

    private struct Style: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color(Theme.key)))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(Theme.edge), lineWidth: 1))
                .opacity(configuration.isPressed ? 0.6 : 1)
                .contentShape(Rectangle())
                .fixedSize()
        }
    }
}

private struct Shortcuts: View {
    @Environment(\.dismiss) private var dismiss

    private let keys = [
        ("↑ ↓ ← →", "Move between items"),
        ("↩", "New item below"),
        ("Type", "Write the item's title"),
        ("⇥  ⇧⇥", "Indent and outdent"),
        ("⌥↑  ⌥↓", "Move the item up or down"),
        ("Space", "Fold or unfold"),
        ("⌫", "Delete the item"),
        ("⌘↩", "Write the item's text"),
        ("Esc", "Back to the outline"),
        ("⌘F", "Search titles and text"),
        ("⌘T", "Show or hide the text"),
        ("⌘C  ⌘V", "Copy and paste items as Markdown"),
        ("⌘Z", "Undo"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Shortcuts").font(.sans(22, .bold)).foregroundStyle(Color(Theme.ink))
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                ForEach(keys, id: \.0) { k, what in
                    GridRow { Text(k).ink(); Text(what).soft() }
                }
            }
            HStack { Spacer(); Key("Done", "Esc") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(28)
        .frame(width: 420)
        .background(Color(Theme.body))
    }
}
