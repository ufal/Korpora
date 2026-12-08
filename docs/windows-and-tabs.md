# Windows and tabs

Status (2026-12-08): findings and a proposal, not built yet. The rule this follows: Korpora behaves like a standard Mac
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

## What Korpora does now

- **Every concordance opens as a tab.** `ConcordanceWindowController` sets `tabbingMode = .preferred`, which also
  overrides the user's system setting (System Settings ▸ Desktop & Dock ▸ *Prefer tabs when opening documents*). The
  only way to get a second concordance window is to drag a tab out, or Window ▸ Move Tab to New Window.
- **File ▸ New Concordance ⌘N** is the only "new" command. There is no New Window, and no Close Window: Close ⌘W closes
  a tab or a window, whichever is in front.
- **No + button in the tab bar**: AppKit shows it only when the responder chain answers `newWindowForTab(_:)`, and
  Korpora doesn't implement it.
- **The Window menu is the bare minimum**: Minimize, Zoom, Bring All to Front, then the windows. AppKit adds its tab items
  (Show Previous Tab, …, Merge All Windows) and the macOS tiling items (Fill, Center, Move & Resize, …) when the
  menu opens. Korpora relies on that and adds no items of its own.
- **The analysis windows can tab too.** Frequencies, Collocations, Dispersion and Extended Context are left at
  `.automatic`, each class with its own tab group. With *Prefer tabs: Always*, or after Merge All Windows, the
  frequency tables of different concordances become tabs of one window, apart from the concordances they belong to.
  They are auxiliary windows and shouldn't tab at all.
- **A shortcut clash to check**: View ▸ Show Tree is ⇧⌘T. Finder and TextEdit use ⇧⌘T for View ▸ Show Tab Bar, which
  AppKit adds to the menu that holds Show/Hide Toolbar, so to Korpora's View menu.
- **Wording**: a tab whose search hasn't run yet says "The search starts when this window is shown"
  (`ConcordanceDocument`), although it's a tab.

## Proposal

1. **File menu, as in Safari**, with the default still a tab:
   - *New Concordance* ⌘N: a new tab in the front concordance window, or a window if none is open.
   - *New Concordance Window* ⌥⌘N: a window of its own.
   - Implement `newWindowForTab(_:)`, so the tab bar gets its + button (a new tab, as ⌘N).
   - *Close Window* ⇧⌘W next to Close, which AppKit retitles Close Tab in a window with tabs.
2. **Respect the system preference** where it applies. ⌘N keeps the tab default: the explicit command, not a fixed
   `.preferred` on every window, so restored windows and dragged-out tabs stay where the user put them.
3. **Analysis windows never tab** (`tabbingMode = .disallowed`). They stay in the Window menu, which lists windows.
4. **Window menu**: keep the system's items, in the HIG's order. Check the menu in a running app (the tab and tiling
   items only appear on opening it), and add nothing Safari doesn't have.
5. **Shortcuts**: if AppKit's Show Tab Bar takes ⇧⌘T, move Show Tree to another key (⌥⌘T is Hide Toolbar; a free
   candidate is ⌃⌘T) and say so in the Help's shortcut page.
6. **Wording**: "tab" where it is a tab, "window" otherwise; the Help's guide gets a short section on windows and tabs.
