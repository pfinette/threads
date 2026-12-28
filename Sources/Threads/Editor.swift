import AppKit
import SwiftUI

// The text editor, from nv. An NSTextView, so spell check, dictation, Services
// and emoji work. Markdown is styled in place and the marks stay visible, dimmed.
// ⌘-click opens a link. ⌘B, ⌘I and ⌘K wrap the selection as Post does.

extension NSAttributedString.Key {
    /// The URL a ⌘-click on this text opens. Set by the styler, never saved.
    static let linkURL = NSAttributedString.Key("linkURL")
    /// The squeezed blank line after a heading. Holds its squeezed paragraph style.
    static let gap = NSAttributedString.Key("gap")
}

final class TextView: NSTextView {
    var keyHandler: ((NSEvent) -> Bool)?
    /// Held here because NSTextStorage keeps its delegate weakly.
    var styler: MarkdownStyler?

    static let font = Theme.mono(14)
    static let inset = NSSize(width: 24, height: 14)
    /// AppKit's own margin on each side of a line.
    private static let padding: CGFloat = 5
    /// Where the text starts, so the tags below line up with it.
    static let leading = inset.width + padding + MarkdownStyler.gutter
    /// The widest the text column grows, 64 characters after the gutter.
    static let measure = ceil(2 * padding + MarkdownStyler.gutter + 64 * ("0" as NSString).size(withAttributes: [.font: font]).width)

    /// AppKit moves the text sideways when the column is wider than the view allows. Keep it over its tags.
    override var textContainerOrigin: NSPoint { NSPoint(x: Self.inset.width, y: Self.inset.height) }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        textContainer?.containerSize = NSSize(width: max(0, min(size.width - textContainerInset.width - 8, Self.measure)), height: .greatestFiniteMagnitude)
    }

    override func keyDown(with event: NSEvent) {
        if !hasMarkedText(), keyHandler?(event) == true { return }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command), let url = url(at: event) {
            NSWorkspace.shared.open(url)
            return
        }
        super.mouseDown(with: event)
    }

    /// The link under the pointer, if the pointer sits on the glyph itself.
    private func url(at event: NSEvent) -> URL? {
        guard let lm = layoutManager, let tc = textContainer, let ts = textStorage, ts.length > 0 else { return nil }
        let p = convert(event.locationInWindow, from: nil)
        let pt = NSPoint(x: p.x - textContainerOrigin.x, y: p.y - textContainerOrigin.y)
        let glyph = lm.glyphIndex(for: pt, in: tc)
        guard lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc).contains(pt) else { return nil }
        return ts.attribute(.linkURL, at: lm.characterIndexForGlyph(at: glyph), effectiveRange: nil) as? URL
    }

    // MARK: Gap after a heading

    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        // Not during a drag, or the text would move under the pointer.
        if !stillSelecting, ranges.count == 1, let r = ranges.first?.rangeValue, r.length == 0 { openGap(at: r.location) }
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
    }

    override func didChangeText() {
        super.didChangeText()
        if selectedRange().length == 0 { openGap(at: selectedRange().location) }
    }

    private func openGap(at caret: Int) {
        guard let ts = textStorage, ts.editedMask.isEmpty else { return }
        styler?.openGap(ts, at: caret)
    }

    // MARK: Marks

    @objc func toggleBold(_ sender: Any?) { wrap("**", "**") }
    @objc func toggleItalic(_ sender: Any?) { wrap("*", "*") }
    @objc func insertMarkdownLink(_ sender: Any?) { wrap("[", "]()", caretInParens: true) }

    /// Wraps the selection in marks. The selection stays on the same text, or the caret lands
    /// between the marks. A link leaves the caret between its parentheses, ready for the URL.
    private func wrap(_ open: String, _ close: String, caretInParens: Bool = false) {
        let r = selectedRange()
        let inner = (string as NSString).substring(with: r)
        let o = (open as NSString).length
        guard shouldChangeText(in: r, replacementString: open + inner + close) else { return }
        replaceCharacters(in: r, with: open + inner + close)
        didChangeText()
        setSelectedRange(caretInParens
            ? NSRange(location: r.location + o + r.length + 2, length: 0)
            : NSRange(location: r.location + o, length: r.length))
    }

    // MARK: Lists

    override func insertNewline(_ sender: Any?) {
        if !apply(caret.flatMap { ListEdit.newline(in: string, at: $0) }) { super.insertNewline(sender) }
    }

    override func insertTab(_ sender: Any?) {
        if !apply(caret.flatMap { ListEdit.indent(in: string, at: $0, outdent: false) }) { super.insertTab(sender) }
    }

    override func insertBacktab(_ sender: Any?) {
        if !apply(caret.flatMap { ListEdit.indent(in: string, at: $0, outdent: true) }) { super.insertBacktab(sender) }
    }

    /// The caret, when there is no selection and no text being composed.
    private var caret: Int? {
        let r = selectedRange()
        return r.length == 0 && !hasMarkedText() ? r.location : nil
    }

    /// Makes the edit as one undoable change. False leaves the key to AppKit.
    private func apply(_ e: ListEdit.Edit?) -> Bool {
        guard let e, shouldChangeText(in: e.range, replacementString: e.text) else { return false }
        replaceCharacters(in: e.range, with: e.text)
        didChangeText()
        setSelectedRange(NSRange(location: e.caret, length: 0))
        scrollRangeToVisible(selectedRange())
        return true
    }
}

// MARK: List editing

/// Return and Tab on list and quote lines. Plain text in, one replacement out, so it tests without a view.
enum ListEdit {
    struct Edit: Equatable {
        let range: NSRange
        let text: String
        let caret: Int
    }

    /// Indent, then `-`, `*`, `+`, `1.` or `1)`, an optional task box, and the space after.
    private static let item = try! NSRegularExpression(pattern: #"^([ \t]*)(?:([-*+])|(\d{1,9})([.)]))( \[[ xX]\])?[ \t]+"#)
    private static let quote = try! NSRegularExpression(pattern: #"^[ \t]*(?:>[ \t]?)+"#)

    /// Return at `caret`. Continues the list or quote, splitting the line at the caret,
    /// or clears an item that has no text. Nil means a plain newline.
    static func newline(in text: String, at caret: Int) -> Edit? {
        let (line, s) = line(in: text, at: caret)
        let all = NSRange(location: 0, length: s.length)
        let prefix: NSRange, next: String
        if let m = item.firstMatch(in: s as String, range: all) {
            let number = m.range(at: 3).location == NSNotFound ? nil : Int(s.substring(with: m.range(at: 3)))
            let marker = number.map { "\($0 + 1)" + s.substring(with: m.range(at: 4)) } ?? s.substring(with: m.range(at: 2))
            let box = m.range(at: 5).location == NSNotFound ? "" : " [ ]"
            prefix = m.range
            next = s.substring(with: m.range(at: 1)) + marker + box + " "
        } else if let m = quote.firstMatch(in: s as String, range: all) {
            prefix = m.range
            next = s.substring(with: m.range)
        } else {
            return nil
        }
        // On the indent or the marker, Return is a plain newline.
        guard caret >= line.location + prefix.length else { return nil }
        if s.substring(from: prefix.length).trimmingCharacters(in: .whitespaces).isEmpty {
            return Edit(range: line, text: "", caret: line.location)
        }
        return Edit(range: NSRange(location: caret, length: 0), text: "\n" + next, caret: caret + 1 + (next as NSString).length)
    }

    /// Tab or ⇧Tab anywhere on a list item shifts the line by two spaces, the nesting the notes use.
    /// Nil leaves the key to AppKit.
    static func indent(in text: String, at caret: Int, outdent: Bool) -> Edit? {
        let (line, s) = line(in: text, at: caret)
        guard item.firstMatch(in: s as String, range: NSRange(location: 0, length: s.length)) != nil else { return nil }
        guard outdent else { return Edit(range: NSRange(location: line.location, length: 0), text: "  ", caret: caret + 2) }
        let lead = s.hasPrefix("\t") ? 1 : (s.hasPrefix("  ") ? 2 : (s.hasPrefix(" ") ? 1 : 0))
        guard lead > 0 else { return nil }
        return Edit(range: NSRange(location: line.location, length: lead), text: "", caret: max(line.location, caret - lead))
    }

    /// The line holding `i`, without its line break.
    private static func line(in text: String, at i: Int) -> (NSRange, NSString) {
        let ns = text as NSString
        var start = 0, end = 0
        ns.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: i, length: 0))
        let r = NSRange(location: start, length: end - start)
        return (r, ns.substring(with: r) as NSString)
    }
}

// MARK: Markdown styling

/// Restyles the edited lines after every edit, plus a line on each side.
/// Every mark lives on one line, so that covers everything an edit can change.
final class MarkdownStyler: NSObject, NSTextStorageDelegate {
    let baseFont: NSFont
    weak var textView: NSTextView?

    /// Body text starts this far in, so heading marks can hang to its left.
    static let gutter: CGFloat = 28

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static let heading = re("^(#{1,5}) ", .anchorsMatchLines)
    private static let table = re("^\\|.*$", .anchorsMatchLines)
    private static let list = re("^[ \\t]*([-*+] |\\d+\\. )", .anchorsMatchLines)
    private static let quote = re("^(> )", .anchorsMatchLines)
    private static let code = re("`([^`\\n]+)`")
    private static let bold = re("\\*\\*([^*\\n]+?)\\*\\*")
    private static let italic = re("(?<![*\\w])\\*([^*\\s][^*\\n]*?)\\*(?![*\\w])|(?<![_\\w])_([^_\\s][^_\\n]*?)_(?![_\\w])")
    private static let link = re("\\[([^\\]\\n]+)\\]\\(([^)\\s]+)\\)")

    /// Heading sizes for levels 1 to 5. Mono runs wide, so the scale stays gentle over the 14 pt body.
    private static let headingSizes: [CGFloat] = [21, 17.5, 15.5, 14, 14]
    private static let markSize: CGFloat = 12

    private static func re(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    init(baseFont: NSFont) {
        self.baseFont = baseFont
        super.init()
    }

    var base: [NSAttributedString.Key: Any] {
        [.font: baseFont, .foregroundColor: Theme.ink, .paragraphStyle: paragraph()]
    }

    /// The body paragraph style, adjusted by `change`.
    private func paragraph(_ change: (NSMutableParagraphStyle) -> Void = { _ in }) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = baseFont.pointSize * 0.5
        p.firstLineHeadIndent = Self.gutter
        p.headIndent = Self.gutter
        change(p)
        return p
    }

    /// The editor lives on the main thread, so its text storage edits arrive there too.
    func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions, range: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters) else { return }
        if let o = opened, o >= range.location { opened = max(range.location, o + delta) }
        let tv = textView
        guard MainActor.assumeIsolated({ tv?.hasMarkedText() }) != true else { return }
        style(storage, around: range)
    }

    // MARK: Gap after a heading

    /// Where the gap that holds the caret starts.
    private var opened: Int?

    /// Gives the gap under the caret a full line's height and squeezes the one the caret left.
    /// Typing there then moves nothing.
    func openGap(_ s: NSTextStorage, at caret: Int) {
        let ns = s.string as NSString
        func gap(_ i: Int) -> (NSRange, NSParagraphStyle)? {
            guard i <= ns.length else { return nil }
            let line = ns.lineRange(for: NSRange(location: i, length: 0))
            guard line.length > 0, let tight = s.attribute(.gap, at: line.location, effectiveRange: nil) as? NSParagraphStyle else { return nil }
            return (line, tight)
        }
        func set(_ p: NSParagraphStyle, _ r: NSRange) {
            if s.attribute(.paragraphStyle, at: r.location, effectiveRange: nil) as? NSParagraphStyle != p { s.addAttribute(.paragraphStyle, value: p, range: r) }
        }
        let here = gap(caret)
        if let o = opened, let (line, tight) = gap(o), line != here?.0 { set(tight, line) }
        if let here { set(paragraph(), here.0) }
        opened = here?.0.location
    }

    /// Styles the lines around `edited`, or the whole text when `edited` is nil.
    func style(_ s: NSTextStorage, around edited: NSRange? = nil) {
        let text = s.string
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)

        // A heading shrinks the blank line after it, so a line's style depends on the line before.
        // Reset the edited lines and the line after them, and match from the line before them.
        var reset = full, area = full
        if let e = edited, NSMaxRange(e) <= ns.length {
            // The line the edit ends in counts too. A Return pushes an old gap down there.
            let lines = NSUnionRange(ns.lineRange(for: e), ns.lineRange(for: NSRange(location: NSMaxRange(e), length: 0)))
            let lo = lines.location > 0 ? ns.lineRange(for: NSRange(location: lines.location - 1, length: 0)).location : 0
            let hi = NSMaxRange(lines) < ns.length ? NSMaxRange(ns.lineRange(for: NSRange(location: NSMaxRange(lines), length: 0))) : NSMaxRange(lines)
            reset = NSRange(location: lines.location, length: hi - lines.location)
            area = NSRange(location: lo, length: hi - lo)
        }
        s.setAttributes(base, range: reset)

        let dim: (NSRange) -> Void = { s.addAttribute(.foregroundColor, value: Theme.soft, range: $0) }
        let claimed = NSMutableIndexSet()
        let free: (NSRange) -> Bool = { !claimed.intersects(in: $0) }

        // Tables already line up in mono. Nothing styles inside them.
        for m in Self.table.matches(in: text, range: area) where free(m.range) {
            claimed.add(in: m.range)
        }

        // Block marks.
        // Headings get room above and sit close to the text they introduce. Their marks hang
        // small in the gutter, so heading text lines up with the body. Deep levels shrink to fit.
        for m in Self.heading.matches(in: text, range: area) where free(m.range) {
            let size = Self.headingSizes[m.range(at: 1).length - 1]
            let line = ns.lineRange(for: m.range)
            let marks = ns.substring(with: m.range) as NSString
            let fit = Self.gutter / marks.size(withAttributes: [.font: Theme.mono(Self.markSize, .semibold)]).width
            let markFont = Theme.mono(Self.markSize * min(1, fit), .semibold)
            let mark = marks.size(withAttributes: [.font: markFont]).width
            s.addAttributes([.font: Theme.mono(size, .bold), .paragraphStyle: paragraph {
                $0.firstLineHeadIndent = max(0, Self.gutter - mark)
                $0.lineSpacing = size * 0.2
                $0.paragraphSpacingBefore = size * 0.55
            }], range: line)
            s.addAttributes([.font: markFont, .foregroundColor: Theme.soft], range: m.range)
            // A blank line after a heading shrinks, so the heading binds to what follows. `openGap` undoes that under the caret.
            let next = NSMaxRange(line)
            if next < NSMaxRange(area), ns.character(at: next) == 10 {
                let tight = paragraph { $0.maximumLineHeight = 8; $0.lineSpacing = 0 }
                s.addAttributes([.paragraphStyle: tight, .gap: tight], range: NSRange(location: next, length: 1))
            }
        }
        for m in Self.list.matches(in: text, range: area) where free(m.range) {
            let marker = (ns.substring(with: m.range) as NSString).size(withAttributes: [.font: baseFont]).width
            s.addAttribute(.paragraphStyle, value: paragraph { $0.headIndent += marker }, range: ns.lineRange(for: m.range))
            dim(m.range(at: 1))
        }
        for m in Self.quote.matches(in: text, range: area) where free(m.range) {
            dim(ns.lineRange(for: m.range))
        }

        // Inline marks. Code claims its range first so nothing styles inside it.
        for m in Self.code.matches(in: text, range: area) where free(m.range) {
            s.addAttributes([.backgroundColor: Theme.quiet], range: m.range)
            dim(NSRange(location: m.range.location, length: 1))
            dim(NSRange(location: NSMaxRange(m.range) - 1, length: 1))
            claimed.add(in: m.range)
        }
        for m in Self.link.matches(in: text, range: area) where free(m.range) {
            let label = m.range(at: 1)
            dim(m.range)
            s.addAttribute(.foregroundColor, value: Theme.ink, range: label)
            if let url = URL(string: ns.substring(with: m.range(at: 2))) {
                s.addAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: Theme.soft, .linkURL: url], range: label)
            }
            claimed.add(in: m.range)
        }
        for (regex, trait) in [(Self.bold, NSFontTraitMask.boldFontMask), (Self.italic, .italicFontMask)] {
            for m in regex.matches(in: text, range: area) where free(m.range) {
                let inner = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
                s.enumerateAttribute(.font, in: inner) { value, r, _ in
                    guard let f = value as? NSFont else { return }
                    s.addAttribute(.font, value: NSFontManager.shared.convert(f, toHaveTrait: trait), range: r)
                }
                dim(NSRange(location: m.range.location, length: inner.location - m.range.location))
                dim(NSRange(location: NSMaxRange(inner), length: NSMaxRange(m.range) - NSMaxRange(inner)))
            }
        }

        // Bare URLs and emails get a dotted underline.
        for m in Self.detector?.matches(in: text, range: area) ?? [] where free(m.range) {
            guard let url = m.url else { continue }
            s.addAttributes([.underlineStyle: NSUnderlineStyle.single.union(.patternDot).rawValue, .underlineColor: Theme.soft, .linkURL: url], range: m.range)
        }

        // Resetting attributes drops the fallback fonts AppKit chose, so emoji vanish until it picks them again.
        s.fixAttributes(in: area)
        let tv = textView
        MainActor.assumeIsolated { tv?.needsDisplay = true }
    }
}

/// A scroll bar without the system's white track.
private final class Scroller: NSScroller {
    override class var isCompatibleWithOverlayScrollers: Bool { true }
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}
}

// MARK: SwiftUI wrapper

/// Shows the selected item's text and writes edits back to the outline.
/// The outline owns undo, so the text view keeps none of its own.
struct TextEditor: NSViewRepresentable {
    @ObservedObject var doc: Doc
    @Environment(\.undoManager) private var undo

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let font = TextView.font
        let tv = TextView(usingTextLayoutManager: false)
        tv.isRichText = false
        tv.allowsUndo = false
        tv.drawsBackground = false
        tv.textContainerInset = TextView.inset
        tv.textContainer?.widthTracksTextView = false
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = true
        tv.insertionPointColor = Theme.ink
        tv.font = font
        let styler = MarkdownStyler(baseFont: font)
        styler.textView = tv
        tv.styler = styler
        tv.textStorage?.delegate = styler
        tv.typingAttributes = styler.base
        tv.delegate = context.coordinator
        // Esc goes back to the outline.
        tv.keyHandler = { [doc] e in
            guard e.keyCode == 53 else { return false }
            doc.focusTree += 1
            return true
        }

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.verticalScroller = Scroller()
        scroll.verticalScroller?.alphaValue = 0.5
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = tv
        context.coordinator.tv = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        guard let tv = c.tv else { return }
        c.doc = doc
        c.undo = undo
        let item = doc.selected
        tv.isEditable = item != nil
        let text = item?.text ?? ""
        if c.id != item?.id {
            c.id = item?.id
            tv.string = text
            tv.setSelectedRange(NSRange(location: 0, length: 0))
            tv.scrollToBeginningOfDocument(nil)
        } else if tv.string != text {
            // Changed by undo or on disk. Keep the caret where it was, as far as the text allows.
            let sel = tv.selectedRange()
            tv.string = text
            tv.setSelectedRange(NSRange(location: min(sel.location, (text as NSString).length), length: 0))
        }
        if c.focusTick != doc.focusText {
            c.focusTick = doc.focusText
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
                tv.scrollRangeToVisible(tv.selectedRange())
            }
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var tv: TextView?
        weak var doc: Doc?
        weak var undo: UndoManager?
        var id: UUID?
        var focusTick = 0

        func textDidChange(_ n: Notification) {
            guard let tv, let id else { return }
            let text = tv.string
            MainActor.assumeIsolated { doc?.edit(id, text: text, undo) }
        }
    }
}
