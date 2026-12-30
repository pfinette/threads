import AppKit
import SwiftUI
import TextKit

// The text editor, from nv. An NSTextView, so spell check, dictation, Services
// and emoji work. Markdown is styled in place and the marks stay visible, dimmed.
// ⌘-click opens a link. ⌘B, ⌘I and ⌘K wrap the selection as Post does.

final class TextView: MarkdownTextView {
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

    /// Mono runs wide, so the heading sizes stay close to the 14 pt body.
    static var look: MarkdownStyler.Look {
        .init(body: font, font: { Theme.mono($0, $1) }, headings: [21, 17.5, 15.5, 14, 14], mark: 12, ink: Theme.ink, soft: Theme.soft, quiet: Theme.quiet)
    }
}

// MARK: SwiftUI wrapper

/// Shows the selected item's text and writes edits back to the outline.
/// The outline owns undo, so the text view keeps none of its own.
struct TextEditor: NSViewRepresentable {
    @ObservedObject var doc: Doc
    @Environment(\.undoManager) private var undo

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let tv = TextView(usingTextLayoutManager: false)
        tv.setUp(font: TextView.font, scrolls: true)
        tv.allowsUndo = false
        tv.textContainerInset = TextView.inset
        let styler = MarkdownStyler(TextView.look)
        styler.textView = tv
        tv.styler = styler
        tv.textStorage?.delegate = styler
        tv.layoutManager?.delegate = styler
        tv.presentsLinks = true
        tv.enableCleanMarkdown()
        tv.typingAttributes = styler.base
        tv.delegate = context.coordinator
        // Esc goes back to the outline.
        tv.keyHandler = { [doc] e in
            guard e.keyCode == 53 else { return false }
            doc.focusTree += 1
            return true
        }

        context.coordinator.tv = tv
        return NSScrollView(around: tv)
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
