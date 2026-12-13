import Foundation

// The outline is one Markdown file. A heading is an item, the words under it are its text,
// and the heading's level is the item's depth. Text before the first heading belongs to the root.

struct Node: Identifiable, Equatable {
    var id = UUID()
    var title: String
    var text = ""
    var kids: [Node] = []
}

enum Outline {
    /// Markdown headings stop at six levels.
    static let maxDepth = 6

    nonisolated(unsafe) private static let heading = /^(#{1,6})(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$/

    static func parse(_ markdown: String) -> Node {
        var stack: [(level: Int, node: Node)] = [(0, Node(title: ""))]
        var lines: [Substring] = []
        var fenced = false

        func flush() {
            stack[stack.count - 1].node.text = trimmed(lines)
            lines = []
        }
        func pop() {
            let n = stack.removeLast().node
            stack[stack.count - 1].node.kids.append(n)
        }

        for line in markdown.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("```") || line.hasPrefix("~~~") { fenced.toggle() }
            if !fenced, let m = line.wholeMatch(of: heading) {
                flush()
                // A skipped level still nests under the heading above it.
                let level = m.1.count
                while stack.last!.level >= level { pop() }
                stack.append((level, Node(title: String(m.2 ?? ""))))
            } else {
                lines.append(line)
            }
        }
        flush()
        while stack.count > 1 { pop() }
        return stack[0].node
    }

    /// One blank line around every heading. Text keeps its own lines.
    static func markdown(_ root: Node) -> String {
        var out: [String] = []
        if !root.text.isEmpty { out.append(root.text) }
        func emit(_ n: Node, _ depth: Int) {
            out.append(String(repeating: "#", count: min(depth, maxDepth)) + " " + n.title)
            if !n.text.isEmpty { out.append(n.text) }
            for k in n.kids { emit(k, depth + 1) }
        }
        for k in root.kids { emit(k, 1) }
        return out.isEmpty ? "" : out.joined(separator: "\n\n") + "\n"
    }

    /// Drops blank lines at both ends and keeps everything between.
    private static func trimmed(_ lines: [Substring]) -> String {
        let blank: (Substring) -> Bool = { $0.allSatisfy(\.isWhitespace) }
        guard let a = lines.firstIndex(where: { !blank($0) }), let b = lines.lastIndex(where: { !blank($0) }) else { return "" }
        return lines[a...b].joined(separator: "\n")
    }
}

// MARK: Addresses

/// An item's place as child indexes from the root. The root itself is `[]`.
typealias Address = [Int]

extension Node {
    subscript(path: Address) -> Node {
        get { path.reduce(self) { $0.kids[$1] } }
        set {
            guard let i = path.first else { self = newValue; return }
            kids[i][Array(path.dropFirst())] = newValue
        }
    }

    func path(to id: UUID) -> Address? {
        if self.id == id { return [] }
        for (i, k) in kids.enumerated() {
            if let p = k.path(to: id) { return [i] + p }
        }
        return nil
    }

    /// Levels in this item and everything inside it.
    var height: Int { 1 + (kids.map(\.height).max() ?? 0) }

    var all: [Node] { kids.flatMap { [$0] + $0.all } }

    var words: Int { text.split(whereSeparator: \.isWhitespace).count }

    /// The items that match, with the items above them so the structure still shows.
    func filtered(_ q: String) -> Node {
        var n = self
        n.kids = kids.compactMap { k in
            let f = k.filtered(q)
            let hit = k.title.localizedCaseInsensitiveContains(q) || k.text.localizedCaseInsensitiveContains(q)
            return hit || !f.kids.isEmpty ? f : nil
        }
        return n
    }

    @discardableResult
    mutating func remove(at p: Address) -> Node {
        var parent = self[Array(p.dropLast())]
        let n = parent.kids.remove(at: p.last!)
        self[Array(p.dropLast())] = parent
        return n
    }

    mutating func insert(_ n: Node, at p: Address) {
        self[Array(p.dropLast())].kids.insert(n, at: p.last!)
    }
}
