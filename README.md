# Threads

> I built Threads for my own use. It has no releases, no support and no roadmap. Fork it freely.

![Threads with a book outline: three parts down the left, their chapters and sections running right, and the selected section's text beside them](assets/screenshot.png)

Threads is a small macOS outliner for planning a book. Items run left to right as a tree, each item holds its own text in a pane beside it, and the whole outline is one plain Markdown file. A red thread runs from the part to the item you're on, so you always see where you are in the book.

## How it works

- **One Markdown file.** A heading is an item, the words under it are its text, and the heading's level is the item's depth, up to six. Text before the first heading stays at the top. Open the same file in any editor and it reads as a normal document.
- **Parts.** Top-level items run down the page with a hairline between them. Their items run to the right.
- **The thread.** One red line runs from the part to the selected item, through every item between. While you drag, it runs to where the item would land.
- **Word counts.** Each item with text shows its word count in grey after its title. A folded item also says how many items it hides. The status line counts the whole book.
- **Keyboard first.** ↑ ↓ stay in a column, ← → go to the item above or the first item inside. ↩ adds an item below, ⇧↩ adds one inside, and typing writes its title. ↩ in the middle of a title splits it in two. ⇥ and ⇧⇥ indent and outdent, ⌥↑ and ⌥↓ move an item, ⌥← and ⌥→ outdent and indent it, Space folds, ⌫ deletes. ⌘↩ goes to the item's text and Esc comes back. ⌘T hides or shows the text pane. ⌘/ lists every shortcut.
- **Drag and drop.** Drag an item, with everything inside it, above, below or into another. Text dragged in from another app, such as a note, comes in as items.
- **Copy and paste.** ⌘C copies an item and everything inside it as Markdown. ⌘V pastes Markdown headings, or plain lines, as items.
- **Format → Clean Markdown** hides the marks around bold, italic, inline code and highlights until the caret enters the text. The file keeps every mark.
- **Markdown text.** The text pane styles bold, italics, code, links, lists and quotes as you write, and ⌘B and ⌘I wrap the selection. ⌘K creates or edits a link. A line in the text that starts with `#` is saved as `\#`, so it stays text.
- **Gaps to fill.** The status line counts every `TK`, `[PASCAL: …]`, `[FACT-CHECK: …]` and `[VERIFY: …]`. Click it to see only the items that still have one.
- **One branch.** ⌘. shows only the selected item and what's inside it. Esc or a click on the headline shows everything again.
- **Find your way.** The path above the text names the items above it, and a click jumps there. ⌘F filters the outline to items whose title or text matches.
- **The file.** The headline is the file's name, and a click renames it. Folds come back when the file reopens.
- **Undo.** Every change is one undo step, and the status line names it.
- **Files.** Threads is a document app, so autosave, Open Recent, File ▸ Revert To and reloading after edits in other apps come from macOS.

![The same outline in dark mode](assets/screenshot-dark.png)

Threads writes one blank line around every heading, so a file from another editor may change spacing the first time Threads saves it.

## Install

Threads is build-only. Build it on your own Mac as [Build](#build) describes. It needs macOS 15 Sequoia or later.

## Font

The text pane uses OpenMono, which ships with Threads. To use another installed monospaced font, give its PostScript name without the weight, then restart Threads. Threads looks for the `-Regular`, `-SemiBold` (or `-Semibold`) and `-Bold` faces and falls back to OpenMono if `-Regular` is missing:

```sh
defaults write local.threads font NordwandMono
```

`defaults delete local.threads font` goes back to OpenMono.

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
- The icon is Phosphor's `plant`, MIT License.
- The app uses Akkurat when it's installed and the system font otherwise. Akkurat is not included.
