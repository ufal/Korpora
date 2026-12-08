# Korpora Help: an Apple Help Book with the query docs, the UD guidelines and a tutorial

Status (2026-12-08): all steps done: the generator, the pando and UD sections, the Help menu, the guide (11 pages) and
the tutorial with 17 screenshots, and the release check. Left: a look at the whole book in Tips, in light and dark.

What was learned building it:
- **The UD docs are Apache 2.0** (the UniversalDependencies/docs repo), not CC BY-SA as first planned: each page
  credits UD, links the original, and names the licence.
- **swift-markdown's `HTMLFormatter` doesn't escape** `<` and `&` in text and code, so the builder uses cmark-gfm directly
  (the same C library, through swift-cmark), which also gives tables.
- **UD writes links three ways**: Markdown, `[PROPN]()` resolved by name, and raw `<a href>` in HTML. So links are
  rewritten in the finished HTML. Links to a heading a page doesn't have (UD's ExtPos page) go to the page.
- **UD's examples are drawn**: 608 of 636 `sdparse` and `conllu` examples become SVG arc diagrams (square arcs, labels,
  tags, word-by-word glosses, light and dark). brat repeats the relations for each gloss line; they're drawn once. The
  28 left are glossed by morpheme, with gloss lines that don't align with the words; they stay as text.
- **macOS 27 shows help in the Tips app**, not Help Viewer. It finds the book only after the app registers it:
  `NSHelpManager.shared.registerBooks(in: .main)` at launch. A page can take some seconds to appear the first time.
- **hiutil 2.0 only writes the CoreSpotlight index** (`Korpora.cshelpindex`, `HPDBookCSIndexPath`); the LSM one is gone.
- **The screenshots are scripted end to end** (`scripts/help-screenshots.sh`), sheets and popovers too, so none are
  taken by hand. Each is a `.corpconc` written by the script, opened in a fresh launch of a Debug Korpora with launch
  arguments for the click (`ScreenshotHook.swift`, Debug only). The UD corpus is imported into a folder of its own.
  Korpora's settings are put aside so the pictures show the defaults, and put back however the script ends; the
  script refuses to run while another Korpora is open, as it shares them. Sheets and popovers are separate windows:
  `help-shots` takes the window with `screencapture -l`, the ones in front of it from the screen, and composites them.
  A collocation form in a document must be written as the app encodes it (`help-shots collocation`), or the document
  doesn't open. Images are shown at half their pixel width (2x).
- **The release check**: `make-release.sh` stops when the book's pando ref isn't `PANDO_REF` or `build-help.sh --check`
  finds it stale. The book carries the app's version, so it is rebuilt after the version bump (the release recipe in
  `docs/project-plan.md`).
- **Universal Dependencies Guidelines stays enabled** whatever the corpus: the pages are bundled and worth reading
  before a corpus is open.

## Context

Users have no documentation in Korpora: there is no Help menu (`AppDelegate.makeMainMenu`, `Korpora/Korpora/AppDelegate.swift`
around line 135, builds App, File, Edit, Query, View and Window only). What they need is scattered: pando's query language
(the pando wiki, MIT licence, 22 pages, no images), its dialects (CWB, Manatee, PML-TQ), and for UD corpora the UD
guidelines (Apache 2.0). The user asked for these in the Mac Help menu, with formatting and images, and for a Korpora
tutorial with screenshots.

What the user decided:
- **A real Apple Help Book**: Help Viewer, with topics in the Help menu's search, indexed with `hiutil`.
- **UD**: bundle the universal pages (POS tags, relations, features); link the language-specific ones online.
- **The tutorial** walks through one UD treebank the user can download (UD English EWT).

## Design

**Sources stay Markdown; the help book is generated and committed.** A build needs no network and no converter.

| Section | Source | Pinned to |
| --- | --- | --- |
| Korpora guide and tutorial | new `docs/help/*.md` with images in `docs/help/images/` (written for users, not the dev notes in `docs/`) | the repo |
| What's New | `docs/release-notes/*.md` | the repo |
| Query language (pando) | the user-facing pages of the pando wiki: PANDO-CQL, PANDO-CQL-Reference, Dependency-Queries, Multivalue-Attributes, Collocations-and-Keyness, Overlapping-and-Nested-Regions, Constituency-and-Nested-Regions, Aligned-Corpora…, Query-Language-and-CQL (dialects, PML-TQ). Left out: install, CLI, server, index layout, TEITOK, benchmark, contributing; links to them go to the GitHub wiki | `scripts/PANDO_REF`, the pando the app bundles, so the docs match the engine |
| UD guidelines | UniversalDependencies/docs (`_u-pos`, `_u-dep`, `_u-feat`, plus the overview pages), with UD's credit and licence on each page and a link to the original | a UD release tag recorded in the generator |

A short Korpora page opens the pando section and maps the wiki's CLI terms to the app: `; count by` is the Frequency
composer, `coll` is Collocations, and options like `--json` don't apply. pando's text itself is not edited.

**Generator**: `scripts/build-help.sh` drives a small Swift tool, `scripts/help-builder/` (a SwiftPM package, built by
the script, not part of the app), on [swift-markdown](https://github.com/swiftlang/swift-markdown), which is cmark-gfm so
it handles tables, plus its `HTMLFormatter`. For each page it:
- strips the Jekyll front matter and Liquid tags from the UD pages and takes the title from the front matter;
- wraps the HTML in one template: a CSS that follows light and dark (`prefers-color-scheme`), the system font,
  monospaced code, and a breadcrumb back to the section index;
- rewrites links between pages to the bundled pages and leaves the rest as web links;
- copies the images, with `@2x` through `srcset`;
- gives the help book its metadata: on the landing page `<meta name="AppleTitle">`, and on every page
  `<meta name="robots" content="anchors">` and anchor names for its headings, so the app can open any heading.

It writes `Korpora/Help/Korpora.help/Contents/{Info.plist, Resources/en.lproj/...}` and runs `hiutil` to make the
search index (check which index macOS 15+ reads, CoreSpotlight `-I corespotlight` or the legacy one, and write that).
The help book's `Info.plist` carries `CFBundleIdentifier cz.cuni.mff.ufal.korpora.help`, `HPDBookAccessPath`,
`HPDBookIndexPath`, `HPDBookTitle "Korpora Help"`, `HPDBookType 3`, and a `CFBundleVersion` raised on every build, so
Help Viewer doesn't show cached pages after an update. It also records the pando ref and the UD tag it was made from.

**The app**:
- `Korpora/Korpora/Info.plist`: `CFBundleHelpBookFolder = Korpora.help`, `CFBundleHelpBookName =
  cz.cuni.mff.ufal.korpora.help`.
- `Korpora/project.yml`: `Help/Korpora.help` as a folder reference in the resources (`type: folder`); then `xcodegen -q`.
- `AppDelegate.makeMainMenu`: a Help menu set as `NSApp.helpMenu`, so AppKit adds the search field. Its items:
  - Korpora Help ⌘? (`NSApplication.showHelp`);
  - Tutorial;
  - Query Language;
  - Dependency Queries;
  - Query Dialects (CWB, Manatee, PML-TQ);
  - Universal Dependencies Guidelines, enabled when the front corpus is UD (the engine already knows, from `UDMetadata`);
  - What's New;
  - Report a Problem… (GitHub issues).

  Each item opens an anchor through `NSHelpManager.shared.openHelpAnchor(_:inBook:)`. A small `HelpAnchors` enum holds
  the anchor names, so later "?" buttons (Frequency and Collocation sheets, the query field) can reuse them.

**Release**: `scripts/make-release.sh` refuses to build when the help book is older than its sources, using a check
mode, `build-help.sh --check`, that regenerates into a temporary folder and compares. It also refuses when the book's
pando ref is not `PANDO_REF`.

## Steps (small commits on main)

0. `docs/help.md`: this plan; a line in `docs/project-plan.md`'s status table.
1. The generator and the pando and UD sections; a test that the generated book is complete: every internal link resolves
   to a file or anchor, every image exists, and every page has a title.
2. The Help menu, `Info.plist` and `project.yml`; open each item by hand.
3. The Korpora guide: Getting started (download EWT, import), Searching (simple, CQL, attributes, value completion),
   the concordance window, Frequencies, Collocations, Dispersion, Trees and the query tree, Subcorpora, Settings,
   Keyboard shortcuts. What's New from the release notes.
4. The tutorial with screenshots. `scripts/help-screenshots.sh` opens saved concordance documents (each is a query with
   its view state) in a running Korpora and captures single windows with `screencapture -o -l <window id>` (window ids
   from `CGWindowListCopyWindowInfo`, in a small Swift helper). It needs Screen Recording for the terminal, granted once
   by the user. Light appearance, 2x. Sheets and popovers that can't be scripted are taken by hand and listed in the
   script's header.
5. The release check in `make-release.sh`; a note in the release checklist.

## Verification

- `scripts/build-help.sh`, then the completeness test passes; `hiutil -Af` on the index lists the expected pages.
- A Debug build: Help ▸ Korpora Help opens the landing page in Help Viewer. The Help menu's search finds "deprel",
  "count by" and "nsubj". Each Help item lands on its anchor. UD Guidelines is enabled with the UD corpus and disabled
  with the sample corpus. Check dark mode.
- After raising the version and rebuilding, the changed pages show (no stale cache).
- Release dry run: `make-release.sh` refuses a stale help book. On the 0.8 smoke VM: Help works in a clean install.
- `scripts/pando-spike.sh test` still passes.

## Open points for the implementation

- The exact UD docs paths and licence wording, read from the repo when writing the UD importer.
- Whether swift-markdown's `HTMLFormatter` covers GFM tables. If not, render the tables in the builder (they are cmark
  nodes).
- Some pando wiki pages are partly developer-facing (CQL reference sections on indexing flags). Leave them in, or ask
  Maarten for a split between user and dev content.
