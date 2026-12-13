import SwiftUI

// Threads: a book outline in one Markdown file. Items run left to right, each with its text beside it.
// A document app, so Open, Recent, autosave, Versions and reloading after outside edits come from macOS.

struct ThreadsApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: { Doc() }) { file in
            DocWindow(doc: file.document, title: file.fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled")
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 820)
        .commands { OutlineCommands() }
    }
}

struct OutlineCommands: Commands {
    @FocusedObject private var doc: Doc?
    private var undo: UndoManager? { doc?.undo }

    var body: some Commands {
        CommandMenu("Outline") {
            Button("New Item") { doc?.add(undo) }
            Button("Indent") { doc?.indent(undo) }.keyboardShortcut("]")
            Button("Outdent") { doc?.outdent(undo) }.keyboardShortcut("[")
            Button("Move Up") { doc?.move(-1, undo) }.keyboardShortcut(.upArrow, modifiers: [.option, .command])
            Button("Move Down") { doc?.move(1, undo) }.keyboardShortcut(.downArrow, modifiers: [.option, .command])
            Button("Fold or Unfold") { doc?.fold() }
            Button("Delete Item") { doc?.delete(undo) }.keyboardShortcut(.delete)
            Divider()
            Button("Write Text") { doc?.showText = true; doc?.focusText += 1 }.keyboardShortcut(.return)
            Button(doc?.showText == false ? "Show Text" : "Hide Text") { doc?.showText.toggle() }.keyboardShortcut("t")
            Button("Search") { doc?.search(true) }.keyboardShortcut("f")
        }
        CommandGroup(replacing: .help) {
            Button("Shortcuts") { doc?.help = true }.keyboardShortcut("/")
        }
    }
}

ThreadsApp.main()
