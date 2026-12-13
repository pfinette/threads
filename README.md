# Threads

Threads is a small macOS outliner for planning a book. Items run left to right as a tree, each item holds its own text in a pane beside it, and the whole outline is one plain Markdown file.

## How it works

- **One Markdown file.** A heading is an item, the words under it are its text, and the heading's level is the item's depth, up to six. Text before the first heading stays at the top. Open the same file in any editor and it reads as a normal document.
- **Parts.** Top-level items run down the page with a hairline between them. Their items run to the right.
- **The thread.** One red line runs from the part to the selected item, through every item between.
- **Keyboard first.** ↑ ↓ stay in a column, ← → go to the item above or the first item inside. ↩ adds an item below, and typing writes its title. ⇥ and ⇧⇥ indent and outdent, ⌥↑ and ⌥↓ move an item, Space folds, ⌫ deletes. ⌘↩ goes to the item's text and Esc comes back. ⌘/ lists every shortcut.
- **Drag and drop.** Drag an item, with everything inside it, above, below or into another. Text dragged in from another app, such as a note, comes in as items.
- **Copy and paste.** ⌘C copies an item and everything inside it as Markdown. ⌘V pastes Markdown headings, or plain lines, as items.
- **Markdown text.** The text pane is nv's editor. It styles bold, italics, code, links, lists and quotes as you write, and ⌘B, ⌘I and ⌘K wrap the selection.
- **Search.** ⌘F filters the outline to items whose title or text matches, with the items above them.
- **Undo.** Every change is one undo step, and the status line names it.
- **Files.** Threads is a document app, so autosave, Open Recent, File ▸ Revert To and reloading after edits in other apps come from macOS.

Headings typed into an item's text become their own items the next time the file opens. Threads writes one blank line around every heading.

## Install

Threads is build-only. Build it on your own Mac as [Build](#build) describes. It needs macOS 15 Sequoia or later.

## Build

Requires Xcode or the Command Line Tools with Swift 6.

```sh
./install.sh              # build and install to /Applications/Werkzeuge
./install.sh --build-only # stop at .build/bundle.noindex/Threads.app
swift test                # the Markdown round trip
```

Set `APPS_DIR` to install somewhere else.

## Credits

- OpenMono, under the SIL Open Font License (`assets/fonts/OFL.txt`).
- The icon is Phosphor's `flow-arrow`, MIT License.
- The app uses Akkurat when it's installed and the system font otherwise. Akkurat is not included.
