import SwiftUI
import TextKit

// Threads: a book outline in one Markdown file. Items run left to right, each with its text beside it.
// A document app, so Open, Recent, autosave, Versions and reloading after outside edits come from macOS.

struct ThreadsApp: App {
    // Each outline is its own window, so macOS window tabs only add menu items.
    init() { NSWindow.allowsAutomaticWindowTabbing = false }

    var body: some Scene {
        DocumentGroup(newDocument: { Doc() }) { file in
            DocWindow(doc: file.document, url: file.fileURL)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands { OutlineCommands() }
    }
}

struct OutlineCommands: Commands {
    @AppStorage("cleanMarkdown") private var clean = true
    @FocusedObject private var doc: Doc?
    private var undo: UndoManager? { doc?.undo }

    var body: some Commands {
        CommandMenu("Outline") {
            Button("New Item") { doc?.add(undo) }
            Button("New Item Inside") { doc?.add(inside: true, undo) }
            Button("Indent") { doc?.indent(undo) }.keyboardShortcut("]")
            Button("Outdent") { doc?.outdent(undo) }.keyboardShortcut("[")
            Button("Move Up") { doc?.move(-1, undo) }.keyboardShortcut(.upArrow, modifiers: [.option, .command])
            Button("Move Down") { doc?.move(1, undo) }.keyboardShortcut(.downArrow, modifiers: [.option, .command])
            Button("Fold or Unfold") { doc?.fold() }
            Button(doc?.zoom == nil ? "Show Only This Branch" : "Show Everything") { doc?.toggleZoom() }.keyboardShortcut(".")
            Button("Gaps to Fill") { doc?.showGaps(true) }
            Button("Delete Item") { doc?.delete(undo) }
            Divider()
            Button("Write Text") { doc?.showText = true; doc?.focusText += 1 }.keyboardShortcut(.return)
            Button(doc?.showText == false ? "Show Text" : "Hide Text") { doc?.showText.toggle() }.keyboardShortcut("t")
            Button("Search") { doc?.search(true) }.keyboardShortcut("f")
        }
        CommandMenu("Format") {
            Toggle("Clean Markdown", isOn: Binding(get: { clean }, set: { CleanMarkdown.enabled = $0 }))
            Divider()
            Button("Bold") { send(#selector(TextView.toggleBold(_:))) }.keyboardShortcut("b")
            Button("Italic") { send(#selector(TextView.toggleItalic(_:))) }.keyboardShortcut("i")
            Button("Link") { send(#selector(TextView.insertMarkdownLink(_:))) }.keyboardShortcut("k")
        }
        CommandGroup(replacing: .help) {
            Button("Shortcuts") { doc?.help = true }.keyboardShortcut("/")
        }
    }
}

/// Sends a Format command to the text, which ignores it unless it has the caret.
@MainActor private func send(_ action: Selector) { NSApp.sendAction(action, to: nil, from: nil) }

ThreadsApp.main()
