# Windows and tabs

Status (2026-12-08): built; to be checked by hand (below). The rule this follows: Korpora behaves like a standard Mac
app, with Safari as the model for windows, tabs and the Window menu (Apple's HIG first, then what Safari and Finder do).

## What the HIG says (macOS)

From [Windows](https://developer.apple.com/design/human-interface-guidelines/windows) and
[The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar), read 2026-12-08:

- **Windows**: "Avoid opening new windows as default behavior unless it makes sense for your app", but "consider
  providing the option to view content in a new window … using a command in a context menu or in the File menu".
  Primary windows (here: concordances) and auxiliary windows ("a specific task", "doesn't allow navigation to other
  app areas": here Frequencies, Collocations, Dispersion, Extended Context). "Use the term window in user-facing
  content."
- **File menu**: *New Item* names the thing created ("Creates a new document, file, or window"). *Close*: "For a
  tab-based window, Close Tab replaces Close", Option gives Close Other Tabs; "In a tab-based window, consider adding a
  Close Window item".
- **View menu**: Show/Hide Tab Bar, Show All Tabs/Exit Tab Overview, Show/Hide Toolbar, Customize Toolbar, Enter/Exit
  Full Screen, in that order. It has no items for managing windows.
- **Window menu**, in this order: Minimize (Option: Minimize All), Zoom (Option: Zoom All), Show Previous Tab, Show
  Next Tab, Move Tab to New Window, Merge All Windows, Bring All to Front (Option: Arrange in Front), then the open
  windows. "Avoid listing panels or other modal views." It doesn't close windows (that is File) or change how they
  look (that is View).

Safari follows this: File has New Window ⌘N, New Tab ⌘T, Close Window ⇧⌘W, Close Tab ⌘W. Its Window menu has the
system's window and tab items, and a + button in the tab bar opens a new tab.

## What Korpora does

Built 2026-12-08, after the user's decision: ⌘N and ⌘T both make a new concordance, in a window or in a tab; the
Window menu lists windows, not tabs; the tabs of a window can be listed too. As in Safari.

- **File ▸ New Window** (⌘N) and **New Tab** (⌘T) (`KorporaDocumentController.newWindow/newTab`). They set a placement
  that `ConcordanceDocument.showWindows()` takes: a tab is added to the front concordance window (`addTabbedWindow`),
  or a window is made if there is none; a window is shown with tabbing off for that moment, whatever the system
  prefers. The tab bar's **+** is `ConcordanceWindowController.newWindowForTab(_:)`, a new tab.
- **Concordance windows are `.automatic`** (they were `.preferred`, which forced every concordance into a tab and
  overrode the system's *Prefer tabs when opening documents*). A document opened from a file, and the one AppKit opens
  at launch, follow the system's preference. Tabs can be dragged out and in as in any app.
- **Auxiliary windows never tab** (`.disallowed`): Frequencies, Collocations, Dispersion, Extended Context, Settings.
  Before, each kind had a tab group of its own, so Merge All Windows put the tables of different concordances into one
  window.
- **The Window menu lists windows** (`WindowsMenuList`): of a window's tabs only the one in front is listed
  (`isExcludedFromWindowsMenu` on the others), kept up to date when a window becomes main or closes and when the menu
  opens. AppKit listed every tab, each being a window.
- **The tabs of a window**: the tab bar, and **View ▸ Show All Tabs** (⇧⌘\), which AppKit provides.

What AppKit adds by itself, seen in the running app (the items appear only once a menu is tracked):
- File: **Close Window** ⇧⌘W and **Close Tab** ⌘W (Option: Close All, Close Other Tabs) in a window with tabs, else
  Close ⌘W.
- View: **Show/Hide Tab Bar** (no shortcut, so no clash with Show Tree ⇧⌘T), **Show All Tabs** ⇧⌘\, **Enter Full
  Screen**.
- Window: Minimize (Minimize All), Zoom (Zoom All), Fill, Center, Move & Resize, Full Screen Tile, Bring All to Front
  (Arrange in Front), Remove Window from Set, **Show Previous Tab** ⌃⇧⇥, **Show Next Tab** ⌃⇥, **Move Tab to New
  Window**, **Merge All Windows**, then the windows.

So Korpora adds no window or tab items of its own beyond New Window, New Tab and the + button.

## Left

- Check by hand in a release build: ⌘N, ⌘T and + with and without a window open; Merge All Windows and Move Tab to New
  Window; the Window menu while tabs are switched, closed and dragged out; the windows coming back after a relaunch
  with their tab groups.
- The New Concordance sheet's name stays: it is the sheet of a new concordance, whichever command opened it.
