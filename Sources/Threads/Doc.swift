import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let markdownText = UTType(importedAs: "net.daringfireball.markdown")
}

/// One outline file and its window's state. Every change to the outline is one named undo step,
/// and the undo manager marks the file for autosave. SwiftUI touches it only on the main thread,
/// apart from reading and writing the file, which use no shared state.
final class Doc: ReferenceFileDocument, @unchecked Sendable {
    static let readableContentTypes: [UTType] = [.markdownText, .plainText]

    @Published var root: Node
    @Published var sel: UUID? { didSet { typing = nil } }
    @Published var editing = false
    @Published var folded: Set<UUID> = []
    @Published var query = ""
    @Published var searching = false
    /// Shows only the items with gaps to fill.
    @Published var gaps = false
    /// The item whose branch fills the outline, or nil for everything.
    @Published var zoom: UUID?
    @Published var showText = true
    @Published var help = false
    /// The last change, or what undo just did, for the status line.
    @Published var note = ""
    /// Ticks that move the keyboard focus.
    @Published var focusTree = 0
    @Published var focusText = 0
    /// The item being dragged inside this window, and where it would land.
    @Published var dragging: UUID?
    @Published var target: Target?

    /// The window's undo manager, for the menu commands.
    weak var undo: UndoManager?

    /// Read by the next title field: put the caret at the start, not the end.
    var caretAtStart = false

    /// The item whose typing already has an undo step, so a run of keystrokes undoes at once.
    private var typing: UUID?

    struct Target: Equatable {
        enum Place { case before, after, inside }
        let id: UUID
        let place: Place
    }

    init() { root = Node(title: "") }

    required init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
        root = Outline.parse(text)
        sel = root.kids.first?.id
    }

    func snapshot(contentType: UTType) throws -> Node {
        // Typing after a save needs a new undo step, or the document wouldn't count as changed.
        typing = nil
        return root
    }

    func fileWrapper(snapshot: Node, configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(Outline.markdown(snapshot).utf8))
    }

    // MARK: Reading

    var shown: Node {
        var n = zoom.flatMap { root.path(to: $0) }.map { Node(title: "", kids: [root[$0]]) } ?? root
        if gaps { n = n.filtered { $0.gaps > 0 } } else if !query.isEmpty { n = n.filtered(query) }
        return n
    }
    var selected: Node? { sel.flatMap { root.path(to: $0) }.map { root[$0] } }

    /// The selected item and the items above it, from its part down.
    var chain: [UUID] { sel.map(chain) ?? [] }

    /// An item and the items above it, from its part down.
    func chain(to id: UUID) -> [UUID] {
        guard let p = root.path(to: id), !p.isEmpty else { return [] }
        return (1...p.count).map { root[Array(p.prefix($0))].id }
    }

    func name(_ id: UUID?) -> String {
        guard let id, let p = root.path(to: id), !root[p].title.isEmpty else { return "an item" }
        return "“\(root[p].title)”"
    }

    // MARK: Changes

    /// Runs `body` on a copy of the outline and keeps the result as one undo step.
    /// `body` returns false to change nothing.
    private func change(_ label: String, _ undo: UndoManager?, _ body: (inout Node) -> Bool) {
        var r = root
        guard body(&r) else { return }
        register(root, label, undo)
        root = r
        typing = nil
        note = label
    }

    private func register(_ old: Node, _ label: String, _ undo: UndoManager?) {
        MainActor.assumeIsolated { registerOnMain(old, label, undo) }
    }

    @MainActor private func registerOnMain(_ old: Node, _ label: String, _ undo: UndoManager?) {
        undo?.registerUndo(withTarget: self) { d in
            let undoing = undo?.isUndoing == true
            d.register(d.root, label, undo)
            d.root = old
            d.typing = nil
            d.note = (undoing ? "Undid: " : "Redid: ") + label.prefix(1).lowercased() + label.dropFirst()
            if d.selected == nil { d.sel = old.kids.first?.id }
        }
        undo?.setActionName(label)
    }

    func edit(_ id: UUID, title: String? = nil, text: String? = nil, _ undo: UndoManager?) {
        guard let p = root.path(to: id) else { return }
        var r = root
        if let title { r[p].title = title }
        if let text { r[p].text = text }
        guard r != root else { return }
        if typing != id {
            register(root, title != nil ? "Renamed \(name(id))" : "Wrote in \(name(id))", undo)
            typing = id
        }
        root = r
    }

    /// Ends a title at `offset` and moves the rest into a new item below, ready to type.
    func split(_ id: UUID, at offset: Int, _ undo: UndoManager?) {
        guard let p = root.path(to: id) else { return }
        let t = root[p].title as NSString
        guard offset > 0, offset < t.length else { return add(undo) }
        let n = Node(title: t.substring(from: offset).trimmingCharacters(in: .whitespaces))
        change("Split \(name(id))", undo) { r in
            r[p].title = t.substring(to: offset).trimmingCharacters(in: .whitespaces)
            r.insert(n, at: Array(p.dropLast()) + [p.last! + 1])
            return true
        }
        sel = n.id
        caretAtStart = true
        editing = true
    }

    /// A new item below the selected one, or first inside it, ready to type.
    func add(inside: Bool = false, _ undo: UndoManager?) {
        let n = Node(title: "")
        let parent = inside ? sel : nil
        var added = false
        change(inside ? "Added an item inside \(name(parent))" : "Added an item", undo) { r in
            if let id = sel, let p = r.path(to: id) {
                guard !inside || fits(p.count + 1, n) else { return false }
                r.insert(n, at: inside ? p + [0] : Array(p.dropLast()) + [p.last! + 1])
            } else {
                r.kids.append(n)
            }
            added = true
            return true
        }
        guard added else { return }
        if let parent { folded.remove(parent) }
        sel = n.id
        editing = true
    }

    func indent(_ undo: UndoManager?) {
        guard let id = sel else { return }
        change("Indented \(name(id))", undo) { r in
            guard let p = r.path(to: id), let i = p.last, i > 0 else { return false }
            let parent = Array(p.dropLast()) + [i - 1]
            guard fits(parent.count + 1, r[p]) else { return false }
            let n = r.remove(at: p)
            folded.remove(r[parent].id)
            r.insert(n, at: parent + [r[parent].kids.count])
            return true
        }
    }

    func outdent(_ undo: UndoManager?) {
        guard let id = sel else { return }
        change("Outdented \(name(id))", undo) { r in
            guard let p = r.path(to: id), p.count > 1 else { return false }
            let n = r.remove(at: p)
            r.insert(n, at: Array(p.dropLast(2)) + [p[p.count - 2] + 1])
            return true
        }
    }

    func move(_ by: Int, _ undo: UndoManager?) {
        guard let id = sel else { return }
        change("Moved \(name(id)) \(by < 0 ? "up" : "down")", undo) { r in
            guard let p = r.path(to: id) else { return false }
            let parent = Array(p.dropLast()), i = p.last!, j = i + by
            guard r[parent].kids.indices.contains(j) else { return false }
            r[parent].kids.swapAt(i, j)
            return true
        }
    }

    func delete(_ undo: UndoManager?) {
        guard let id = sel, let p = root.path(to: id) else { return }
        let inside = root[p].all.count
        var next: UUID?
        change("Deleted \(name(id))" + (inside > 0 ? " and \(inside) inside" : ""), undo) { r in
            r.remove(at: p)
            let siblings = r[Array(p.dropLast())].kids
            next = siblings.isEmpty ? (p.count > 1 ? r[Array(p.dropLast())].id : nil) : siblings[min(p.last!, siblings.count - 1)].id
            return true
        }
        sel = next
    }

    /// Moves an item, and everything inside it, next to or into another.
    func place(_ id: UUID, _ t: Target, _ undo: UndoManager?) {
        change("Moved \(name(id)) \(t.place == .inside ? "into" : t.place == .before ? "above" : "below") \(name(t.id))", undo) { r in
            guard id != t.id, let p = r.path(to: id), let tp = r.path(to: t.id), !tp.starts(with: p) else { return false }
            let n = r.remove(at: p)
            guard let to = r.path(to: t.id) else { return false }
            let dest = t.place == .inside ? to + [r[to].kids.count] : Array(to.dropLast()) + [to.last! + (t.place == .after ? 1 : 0)]
            guard fits(dest.count, n) else { return false }
            if t.place == .inside { folded.remove(t.id) }
            r.insert(n, at: dest)
            return true
        }
    }

    /// Adds Markdown below the selected item, or at `t`. Plain lines become items.
    func paste(_ text: String, at t: Target? = nil, _ undo: UndoManager?) {
        var items = Outline.parse(text).kids
        if items.isEmpty {
            items = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.map { Node(title: $0) }
        }
        guard !items.isEmpty else { return }
        let t = t ?? sel.map { Target(id: $0, place: .after) }
        change("Pasted \(items.count == 1 ? "an item" : "\(items.count) items")", undo) { r in
            var dest: Address = [r.kids.count]
            if let t, let to = r.path(to: t.id) {
                dest = t.place == .inside ? to + [r[to].kids.count] : Array(to.dropLast()) + [to.last! + (t.place == .after ? 1 : 0)]
            }
            guard items.allSatisfy({ fits(dest.count, $0) }) else { return false }
            for (i, n) in items.enumerated() { r.insert(n, at: Array(dest.dropLast()) + [dest.last! + i]) }
            return true
        }
        sel = items[0].id
    }

    /// The selected item and everything inside it, as Markdown starting at `#`.
    var copied: String? { selected.map { Outline.markdown(Node(title: "", kids: [$0])) } }

    /// Whether `n` fits at `depth` without going past six levels. Says so when it doesn't.
    private func fits(_ depth: Int, _ n: Node) -> Bool {
        guard depth + n.height - 1 <= Outline.maxDepth else {
            note = "Can't go deeper than \(Outline.maxDepth) levels, the most Markdown headings allow."
            return false
        }
        return true
    }

    // MARK: Moving around

    enum Direction { case up, down, left, right }

    /// Up and down stay in the selected item's column. Left goes to the item above it, right to its first item.
    func go(_ d: Direction) {
        let shown = shown
        guard let id = sel, let p = shown.path(to: id) else { sel = shown.kids.first?.id; return }
        switch d {
        case .left:
            if p.count > 1 { sel = shown[Array(p.dropLast())].id }
        case .right:
            folded.remove(id)
            if let k = shown[p].kids.first { sel = k.id }
        case .up, .down:
            let column = visible(shown).filter { $0.depth == p.count }.map(\.id)
            guard let i = column.firstIndex(of: id) else { return }
            let j = i + (d == .up ? -1 : 1)
            if column.indices.contains(j) { sel = column[j] }
        }
    }

    /// Selects an item from the path above the text, leaving a zoom that hides it.
    func jump(_ id: UUID) {
        if let z = zoom, !chain(to: id).contains(z) { zoom = nil }
        editing = false
        sel = id
        focusTree += 1
    }

    /// Shows only the selected item's branch, or everything again.
    func toggleZoom() {
        zoom = zoom == nil ? sel : nil
        focusTree += 1
    }

    func showGaps(_ on: Bool) {
        if on { searching = false; query = "" }
        gaps = on
        focusTree += 1
    }

    func visible(_ n: Node, _ depth: Int = 0) -> [(id: UUID, depth: Int)] {
        let mine = depth > 0 ? [(id: n.id, depth: depth)] : []
        return folded.contains(n.id) ? mine : mine + n.kids.flatMap { visible($0, depth + 1) }
    }

    func fold() {
        guard let id = sel, selected?.kids.isEmpty == false else { return }
        if folded.remove(id) == nil { folded.insert(id) }
    }

    // MARK: Folds

    /// Every item as the titles down to it, for keeping folds between launches.
    private func titled(_ n: Node, _ above: String = "") -> [(path: String, id: UUID)] {
        n.kids.flatMap { k in
            let p = above + "\u{1F}" + k.title
            return [(p, k.id)] + titled(k, p)
        }
    }

    var foldKeys: [String] { titled(root).filter { folded.contains($0.id) }.map(\.path) }

    func restoreFolds(_ keys: [String]) {
        let keys = Set(keys)
        folded = Set(titled(root).filter { keys.contains($0.path) }.map(\.id))
    }

    func search(_ on: Bool) {
        if on { gaps = false }
        searching = on
        if !on {
            query = ""
            focusTree += 1
        }
    }
}
