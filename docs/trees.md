# Trees: showing the dependency tree of a sentence (plan, 2026-11-08; revised 2026-12-03; done 2026-12-03)

Status: plan only, nothing built. **Next big feature after 0.6. Not blocked any more:** pando's `fragment` option (in the pinned
a7dbe56) carries a hit's whole sentence with every token's head, checked 2026-12-03 (see "The data"). First for the concordance
(arcs under a line, and a tree window); later maybe for queries (a query drawn as a tree, see the node-picker notes in the frequency
and collocation design) and for frequency results.

## What the user gets

Two places, both for a corpus with dependencies, in KWIC and Sentence view alike (the tree is always of the hit's whole sentence):

1. **Arcs under the line, in the concordance itself** (the user, 2026-12-03). Expanding a line (its disclosure triangle, or the
   expand command) can show the sentence's dependency arcs directly below the row, instead of the extended context. Which one an
   expansion shows is a setting; with arcs there, **double-click opens the extended context in its window**, so both stay one
   gesture away. See "Arcs as the line's expansion" below.
2. **A tree window**: a button on the right border of a row (or View > Show Tree for the selected row) opens the tree of that
   sentence in a small window that stays beside the concordance and follows the selected row; arrow keys step to the previous and
   next hit. Arcs or the PDT-style tree, with the node inspector.

## Two drawing styles (from the request)

1. **`tikz-dependency` style** (as in LaTeX papers): the words in one line, arcs above the line from head to
   dependent, labels on the arcs, the root marked by an arrow from above. Compact, readable for long
   sentences, familiar from papers. UD's own viewers (brat, Grew, UD Annotatrix) draw it this way too.
2. **PDT style** (the UDPipe web service, Treex): a real tree. The root at the top, children below their
   head, left to right in word order, the word and its label in each node. Better for seeing the
   shape of the structure and deep nesting; wide for long sentences.

The UDPipe viewer is a minified build of **`ufal/js-treex-view`** (MIT, Copyright 2015 ÚFAL; 1,626 lines of
JavaScript with jQuery and d3). The licence allows reuse, but a JavaScript library in an AppKit app means a
`WKWebView` and a bundled toolchain, so **we do not reuse the code, we take its algorithm and look** (below)
and keep the copyright notice in `docs/` where we cite it.

## What js-treex-view does (read from the source, 2026-11-08)

**Tree layout** (`lib/Layouts.js`, `tree()`): about 40 lines.
1. Sort the nodes in word order. Each node's row is its **depth** (root 0).
2. Row heights: the tallest node of each row; row *d* starts at the sum of the heights above it plus
   `(nodeYSkip + marginY) * d` (constants: `nodeXSkip` 10, `nodeYSkip` 5, margins 2).
3. x, walking the nodes in word order with a running `left`: `left` = the larger of (`left` + `nodeXSkip`) and
   (right edge of the last node already placed **in the same row**) + `nodeXSkip`; the node's x is `left` plus
   a 2-pixel step per node.
So **x never goes backwards in word order, nodes in one row never overlap, and a parent is not centred over
its children**: it sits at the x its own word order gives it (the layout is an *order-preserving* tree, so a
reader can still read the sentence left to right across the tree; edges slant). No tree-shape optimisation
is needed, which makes it simple, fast and stable between sentences. It works for non-projective trees
as they are. That is the layout we build for the Tree style.

**Drawing** (`lib/Stylesheet.js`, a-layer): a node is a small circle (r 3.5, a-nodes pink `#ff6666`, 1 px
`#555` outline) and **below it a label** on a white 90% box, 12 pt Arial, several lines (form; then other
attributes, each line can carry its own colour). Edges are straight 2 px `#555` lines between node centres
(a dashed 1 px line for some functors in the t-layer, not needed). Several trees (layers, languages) are
drawn side by side with a 10 px gap. A constituency variant puts the leaves on the bottom row and draws
right-angled ("Manhattan") edges with dashed leaf links: not needed for UD.

**Interaction** (`TreeView.js`, `Attributes.js`, `Hint.js`):
- *Hover* a node: its word in the sentence text above the tree is highlighted, and a tooltip (`hint`)
  follows the pointer.
- *Click* a node: it is selected (red 1.5 px outline, 10% red fill); clicking it again deselects. The
  selection opens a **300-pixel side panel with a table of the node's attributes**: name and value rows,
  bold names, sorted by name, **nested attributes expandable** (a row whose value is a group opens as a
  sub-table), and a **"hide empty" checkbox, on by default**.
- *Click a word in the sentence text*: a ring grows from the node and fades (1 s), so the eye finds where
  the word is in the tree.
- A pager steps through the sentences (bundles) of a document.

## What we take from it
- The **order-preserving tree layout** for the Tree style: exactly the three steps above, in Swift, with the
  word widths measured in the script fonts. It is a function from (depths, node sizes) to points, unit-tested.
- The **look**: dot plus label below, thin grey straight edges, the label's second line being the relation
  (the original shows the PDT's `afun` in dark blue; we show `deprel`), colours from the system palette.
- The **interaction**: sentence strip above the tree with hover and click linking (here also the matched words
  in the match colour); selecting a node opens an **attribute inspector**, here an `NSOutlineView` in a side
  panel: `id`, `form`, `lemma`, `upos`, `xpos`, `head`, `deprel`, then `feats` as an expandable group (one row
  per feature, `Number=Sing`), then `misc` and every other token attribute of the corpus; "Hide empty" on by
  default; Copy value on a row; the same tooltip as in the concordance on hover; the ring pulse when a word is
  clicked in the strip.
- Not taken: layers, zones, Treex file loading, constituency drawing.

**Recommendation: draw both ourselves in AppKit/CoreGraphics, with a toggle** (Arcs | Tree). Arcs first as
the default for a concordancer (the sentence stays in one line and reads like the row above it); the Tree
style is the js-treex-view layout, which is as short as the arcs one. Both need the same layout inputs, so the second style is a
second drawing routine, not a second feature.

Why native and not a web view: the fonts and sizes per script and the per-corpus language (typography.md)
apply to the tree's words as well, with the same resolver; copying, drag, printing and PDF export are the
system's; no web content in a corpus tool; and a window of 20 to 80 words is trivial to draw.

## What the tree needs: the data

For one sentence: for every token its **id, form, lemma, upos, feats, head and deprel**, and the
information which tokens the query matched, and which node each is (for highlighting in the nodes' colours).

**Answer (checked 2026-12-03, against the release's own `libpando` at a7dbe56 and the full UD index): pando's `fragment` option
gives all of it, through the C API, today.** A query page with `"sentence": true, "fragment": true` and `attrs` = the attributes
wanted carries, for each hit, `fragment`: the hit's sentence as XML,
`<s id="s-663065"><tok id="w-9933279" lemma="in" upos="ADP" deprel="case" head="w-9933280">In</tok> ...</s>`.
- **The whole sentence, exactly**: one `<s>` from its first to its last token. A hit across a sentence boundary
  (`[form="\."][form="The"]`) gives both sentences in full, as two `<s>` elements, each with its own `root`.
- **Heads link to ids**: `id` is `w-<corpus position + 1>` (UD corpora have no `id` attribute of their own: the CoNLL-U ID column is
  not indexed), and `head` is another token's `id` in the same `<s>`. The root has `deprel="root"` and **no** `head` attribute.
  So the tree is built by id, not by order (the context-attribute code matches by order; this one must not).
- **Which tokens matched, and as which node**: the hit's `highlight_map` has `match` (token ids) and `groups` with the named nodes
  (`a:[upos="VERB"] > b:[deprel="nsubj"]` gives `{"id": "a", "tok_ids": ["w-3"]}, {"id": "b", ...}`); the hit's `tokens` also give
  `group` per token. The concordance's own node mapping (`KWICToken.node`) applies as well.
- **Attributes**: whichever are asked in `attrs` (form is the element's text); an attribute that is empty or `_` is left out.
  `misc` is not a token attribute in pando's UD index (some of its keys are: `Gloss`, `Translit`, `CorrectForm`, `Vform`, ...), so the
  inspector shows the ones the corpus has.
- **Multiword tokens** (`del` = `de` + `el`): the fragment has the syntactic words only, which is what the tree draws. The surface
  form is a `contr` region (`contr_form`); the sentence strip can show it later (open question 6).
- **Empty nodes** (`24.1` in EWT): not indexed, so not in the fragment; they belong to the enhanced graph only, the basic tree is
  complete without them. Enhanced dependencies are a separate relation (`relation.deps` in `corpus.info`), not in the fragment.
- **Cost**: one hit with its sentence and six attributes, about 6 KB of JSON and well under 2 ms (warm) on the whole UD collection.
  Asking for one hit when a line is expanded is instant; a page of hits with fragments is the cost measured for context attributes
  (docs/concordance-nodes.md: 42 ms for 751 hits).

So no pando request is needed. The earlier finding (2026-11-08: "heads are not reachable through the C API", only the CLI's
`--conllu`) is superseded: the fragment's `head` was not known then. A `"conllu": true` option would still be nice for "Copy CoNLL-U"
with the original IDs, comments and MWT lines, but the tree does not wait for it: the copy can be written from the fragment (IDs
renumbered from 1, `# sent_id` and `# text` from the `s` attributes where the corpus has them).

## Design

**Engine layer** (`KorporaEngine`): `SentenceTree` (tokens in order: id, form, lemma, upos, feats, deprel, every other attribute
asked for, `head` as an index into the tokens or nil for the root; `matched` and the node of each matched token; the sentence's
`sentID` and `text` where the corpus has them; several trees when the hit crosses a sentence boundary), and one method on
`ConcordanceHandle`, `sentenceTrees(forViewRow:attributes:) async throws -> [SentenceTree]`; whether a corpus has dependencies at
all is `CorpusInfo.hasDependencies` (pando's `has_deps` in its info). The pando implementation asks pando for that one hit with `sentence` and `fragment` and parses the
fragment with what `PandoFragment` already does, building heads by id. The mock engine returns a fixed tree for tests.

**Layout** (pure functions, unit-testable without a window):
- *Arcs*: x positions from word widths (measured with the script fonts) and a gap; an arc per dependency;
  height proportional to the span, so that nested arcs nest and crossing arcs show non-projectivity;
  label centred on the arc; root arrow. Long sentences: horizontal scroll, not shrink.
- *Tree*: the order-preserving layout of js-treex-view (above): depth rows, x in word order, no overlap in a
  row; a straight edge from each node to its head.
- Enhanced dependencies (the CoNLL-U column 9, `10:nsubj|...`): not drawn in the first version.

**View** (`SentenceTreeView`, an `NSView` in an `NSScrollView`): draws with CoreGraphics and the same
`ScriptFontResolver` fonts; colours from the system palette (dark mode); matched words in the
concordance's match colour; hover shows lemma, upos and feats in a tooltip (as the concordance tooltips do);
click on a word selects it and opens the attribute inspector (above). Accessibility: each word is an accessibility element with its
head and relation as the label.

**Window**: `SentenceTreeWindowController`, one window that follows the selected row (so there are not
twenty windows), with Arcs | Tree, previous and next hit, Copy as image, Save as PDF/SVG, and "Copy CoNLL-U"
(the sentence, ready to paste into a treebank tool).

**Button**: a small tree glyph at the right border of the row (a trailing accessory in the
KWIC cell), shown only for corpora with dependencies; also View ▸ Show Tree (⌥⌘T) for the selected row. It
loads the one sentence on demand (one request for one hit: a few milliseconds), never the page.

### Arcs as the line's expansion (added 2026-12-03, the user's request)

Today a line expands in place to show its **extended context** (Settings > Concordance, "Extended context display: Window | Inline";
with "Allow several at once" a disclosure triangle per line), and double-click shows the extended context in the chosen place.

New: **what an expanded line shows is a setting**, Settings > Concordance, "Expanding a line shows: Extended context | Dependency
arcs" (arcs only offered, and only used, for a corpus with dependencies; a corpus without them falls back to the extended context).
With **Dependency arcs**:
- the disclosure triangle (and the expand command, the same one the inline extended context uses) opens a strip **below the row**,
  the width of the table, with the sentence's arcs drawn as in the arcs style: words in sentence order on one line, arcs above them,
  relation labels on the arcs, the root arrow, the matched words in the match colour or the nodes' colours;
- **double-click opens the extended context in its window**, whatever "Extended context display" says (inline is taken by the arcs);
- several lines can be open at once, as with the inline extended context (the row height comes from the arcs' height, the deepest
  nesting); a long sentence scrolls sideways inside its strip, the row does not grow wider than the table;
- hovering a word shows the same tooltip as in the concordance; clicking a word opens the tree window on that word (and its
  inspector), so the strip is the quick look and the window the full one.

The strip is the same `SentenceArcsView` the window uses (a view, not a cell drawing), in the expanded row's view; layout and drawing
are shared. It loads the one sentence when the row is expanded, and keeps it while the lines are loaded.

## Open questions
1. ~~Which pando route?~~ Settled 2026-12-03: the `fragment` option, already in the pinned pando (see "The data").
2. A hit across a sentence boundary: the fragment gives every sentence it touches in full. The arcs strip draws them one after
   another with a gap; the window shows the sentence of the first matched token, with a "next sentence" step.
3. Corpora without dependencies (no `relation.head` in the corpus's info): no button, no arcs choice; an expansion shows the
   extended context. SYN 2025 has `relation.head` (labelled by `deprel`), so it gets trees too; unlike UD's, its relation is not
   flagged `tree,acyclic` in `corpus.info`, so a parsed corpus can have a broken tree: a cycle, no root, a head outside the sentence. Such a sentence is **not drawn**: the
   strip or window says "This sentence's parse tree is invalid" with the reason (the user, 2026-12-03). The check is in the engine
   (`SentenceTree.problem(heads:)`): an invalid tree keeps its words but has no heads and says why (`problemDescription`), so a
   view can't draw it by mistake; the check walks each word once and never loops on a cycle.
4. ~~SVG export~~ Done in step 4: the drawings draw on a `TreeCanvas`, AppKit's or one that writes SVG.
5. Left-to-right scripts only in the first version; right-to-left (Arabic, Hebrew) mirrors the word order
   and needs the layout to be flipped. Plan for it in the layout inputs (a `direction`), build later: issue #17 (milestone
   Future Ideas).
6. Multiword tokens: show the surface form (`del`) over its syntactic words in the strip, as UD viewers do? Needs the `contr`
   region of the sentence (not in the fragment); later: issue #18 (milestone Future Ideas).

## Steps
1. Engine: `SentenceTree`, `sentenceTrees(at:)` from the fragment (heads by id, several sentences, the root), tests against pando
   (UD sentences, a non-projective one, a hit across a boundary, a two-node query's nodes). Arcs layout as pure functions, tested.
2. `SentenceArcsView`; **the arcs strip as a line's expansion** with its setting, double-click to the extended context window.
2b. (Done, the user's requests after trying step 2) Square | Round | Curved arcs to compare; the arcs under a line centred on the
   Match column; the extended context window resizable, with Text | Arcs | Tree in its header (so the Tree layout of step 4 is
   built, and the window is the tree window for now).
3. (Done, see "Step 3") The tree window's rest: View > Show Tree, a hit across a boundary one sentence at a time, the inspector
   (2f). Not done, by decision (2026-12-03): a click on a word in the concordance's arcs strip opening the window (a click there
   stays the table's).
4. (Done, see "Step 4") Export (image, PDF, SVG; CoNLL-U dropped, the user, 2026-12-03); the Tree style's hover and click
   linking.
5. (Done) Docs: this page's "Built" section; project plan. The plan is done; what is left are open questions 5 and 6,
   issues #17 and #18.
6. (Done, see "Step 6") A query as a tree: in the Frequency and Collocation sheets (nodes picked there as in the strips), in
   the frequency results (what is counted of each node under it) and under the concordance's query field, as it is typed
   (the user chose all three, and the labels: badge + conditions, 2026-12-03).

## Built

**Step 1 (2026-12-03): the data and the arcs layout, no UI yet.**
- Engine: `SentenceTree` (`KorporaEngine/SentenceTree.swift`): tokens with form, attributes, `head` (an index), `isMatch`,
  `node`; `problem` (`noRoot`, `cycle`, `headOutside`) and `problemDescription`; `depths`. `SentenceTree.trees(fromHit:nodeCount:)`
  reads a hit's fragment: one tree per `<s>` (`PandoFragment.sentences`), heads by id within the sentence (a corpus's own ids
  repeat across sentences), the matched words by position (the match starts at index `left.count` of the fragment), nodes when the
  query's listed tokens are its nodes (`nodeCount`, as for `KWICToken.node`). `PandoConcordance.sentenceTrees(forViewRow:attributes:)`
  asks for that one hit with `sentence` and `fragment` (`deprel` always among the attributes). `CorpusInfo.hasDependencies` from
  `has_deps`. Tests: `SentenceTreeTests` (11; the pando ones on small fixtures: a whole sentence with heads, a two-node query's
  nodes, a hit across a boundary, a non-projective sentence).
- App: `DependencyArcsLayout` (`Views/DependencyArcsLayout.swift`), pure: word positions from widths and a gap; arc levels from the
  shortest span up (1 + the highest overlapping arc already placed, a shared end is not an overlap), so nested arcs nest, crossing
  ones differ; arc ends spread on a word (leftward ones on its left half, rightward on its right, the longer outside, clear of a
  root's arrow); the roots with their arrow's x. Tests: `DependencyArcsLayoutTests` (7).

**Step 2 (2026-12-03): the arcs under an expanded concordance line.**
- Settings > Concordance, "Expanding a line shows: Extended context | Dependency arcs" (`AppSettings.lineExpansion`,
  `LineExpansion`; the extended context by default, as before). Arcs apply only to a corpus with dependencies
  (`ConcordanceDocument.hasDependencies`); otherwise an expansion is the extended context as it was.
- With arcs: the disclosure column is shown (also without "Allow several at once"; that setting still decides whether opening one
  closes the others); the triangle, or "Show Dependency Arcs" in the row's menu, opens the arcs below the line, whose cells stay at the
  top, one row high; double-click (and "Extended Context...") opens the extended context in its window. Changing the setting closes
  the open expansions. `ConcordanceViewController`: `expandedTrees`, `toggleArcs`, `applyArcsOverlay` (`DependencyArcsOverlay`, a
  scroll view that scrolls a long sentence sideways, found in a recycled row view by its class like the extended-context overlay).
- `SentenceArcsView`: the words in the script fonts (`KWICCellView.styledText`), matched ones bold in the match colour or their
  node's colour, `upos` small under each word, arcs with rounded corners and the relation in a gap of the line, an arrowhead at the
  dependent, an arc between two matched words in the match colour, the root's arrow with its label from one level above. A label
  wider than its arc widens the gap after the arc's left word (a few rounds of layout). Several sentences side by side. An invalid
  tree: its words and "This sentence's parse tree is invalid." with the reason, no arcs. Tooltips on the words: form; lemma, upos,
  relation and the head; feats.
- Tests: `DependencyArcsExpansionTests` (the view's size, a broken tree, and in a real window: the triangle shown, the row growing
  with the arcs of the right sentence below its line, closing again; with the extended context chosen nothing changes).
- Seen as rendered images (a non-projective sentence, a broken one), light and dark: not yet in the running app. Known: a label
  can sit on a vertical line that passes through it (no background behind labels, since a selected row's colour would show it).

**Step 2b (2026-12-03): corners, centring, and the extended context window with the trees.**
- Settings > Concordance, "Arc style: Square | Round | Curved" (`AppSettings.arcStyle`, `ArcStyle`; round by default), for comparing;
  it may go. Square: up, across, down with slightly rounded corners (step 2's look). Round: half ellipses standing on the line (as in
  the Quinductor paper's figures). Curved: displaCy's arc (Stanza draws with it), one cubic with both handles above the ends, the
  label standing on the arc (an extra half level on top keeps the highest labels and the root's label apart). The label's gap in
  the square and round styles is a clip around the label. The layout's room for a label depends on the style. The arcs redraw when
  the setting changes.
- The arcs under a line are centred on the concordance: `AnchoredClipView` holds the tree's middle under the middle of the Match
  column, as near as fits; a sentence wider than the line starts scrolled so its hit (`SentenceArcsView.matchCentreX`) is there.
  (First built holding the hit under the match, which pushed a tree whose hit is near its start to the right edge.) Re-anchored
  when the columns resize (`columnDidResize` re-applies the overlays).
- The extended context window: it can be resized (it couldn't because its content view controller set `preferredContentSize`, which
  pins a window's size; now `contentMinSize` 360x200). In a corpus with dependencies its header has **Text | Arcs | Tree**, for that
  window alone (`ExtendedContextDisplay`); the first switch to a drawing reads the hit's trees (`ConcordanceDocument.sentenceTrees`).
  The drawings scroll both ways and stand centred while narrower than the window. File > Print prints the drawing showing; Export
  still exports the passage (drawings' export is step 4).
- The Tree style (`DependencyTreeLayout`, `SentenceTreeView`): js-treex-view's order-preserving layout (rows by depth, x never going
  back, nodes in a row never overlapping); a dot per word, the word and the relation (blue) under it on a text-background box, straight
  grey edges between dots, matched words and dots in the match or node colour, an edge between two matched words in the match colour.
  An invalid tree: its words in a row and the message. Same tooltips as the arcs.
- Tests: `DependencyTreeLayoutTests` (4), `ExtendedContextWindowTests` (4: resizing, no switch without dependencies, the switch
  reading the trees once and showing each drawing, another window keeping its own; the anchoring arithmetic).
- Seen as rendered images (arcs both corners, the tree, the window in each mode, two expanded concordance lines).

**Step 2c (2026-12-03): colours, and a crash.**
- Crash: hovering a word in the arcs or the tree crashed in `-[NSToolTipManager displayToolTip:]`. The tooltips were added with an
  `NSString` as their owner, and a tooltip's owner is not retained, so it was freed before the tooltip showed. Both views are now
  their tooltips' owner (`NSViewToolTipOwner`, the text looked up by the point). `TreeColorsTests` asks each view for a tooltip.
- Colours (`TreeColors`): words, relations (edge labels), edges and nodes, each a setting (Settings > Appearance, "Dependency trees",
  with Defaults). The defaults follow light and dark and keep clear of the query nodes' palette and the match red (tested): the
  words in the text colour, the relations dark gold (they were blue, the first node's colour), the edges slate grey, the nodes
  grey. Where one comes too close to a colour the hit's words are drawn in (also a colour the user picked), it gives way to the
  first of a few alternatives clear of them all. An edge between two matched words stays in the match colour.

**Step 2d (2026-12-03): Square | Round | Slanted, no crossings, Settings > Trees.**
- A crossing that wasn't the tree's: where several arcs left a word the same way, the longer (higher) one stood outside the shorter,
  so its side rose through the shorter arc's top (in every style; "hearing" in the test sentence). `DependencyArcsLayout` now puts
  the longer nearer the word's middle; then an arc with a flat top clears the arcs nested in it (`DependencyArcsLayoutTests`).
- Styles (`ArcStyle`): Square (step 2's); Round, a continuous curve, quarter-circle corners up to one and a half levels (all curve
  for a low arc; steep enough at the ends to clear the lower arcs ending beside it, which the half ellipse was not); Slanted,
  straight sides leaning in by 4 + 2 per level (at most a quarter of the arc), so the sides on a word fan out from it without
  crossing, with the ends closer together on the word (3 points against 6). The curved (displaCy) and elliptical styles are gone.
  The layout makes room for a label on the flat top by the style's ends (`endRoom`). An arrowhead points along its side.
- Settings > Trees (`TreesSettingsViewController`): the arc style; the attributes under each word, for the arcs (`upos`) and for
  the tree (`deprel`) apart, a line each under the form (`AppSettings.arcWordLabels`, `treeNodeLabels`); the colours, moved from
  Appearance: words, labels (the attributes under a word but the relation, new), relations (on an arc, and under a word wherever
  `deprel` is chosen), edges, nodes, and Defaults. "Expanding a line shows" stays in Settings > Concordance.
- Tests: `TreesSettingsTests` (the fields, the drawings following the labels, every style drawing).

**Step 2e (2026-12-03): round arcs that are round, a corner radius.**
- Square: up, across a flat top and down, the corners quarter circles of the radius set in Settings > Trees ("Corner radius",
  0-24 pt, 12 by default; an arc's height and length can only make it smaller). 24 is the most that keeps a corner clear of the
  lower arcs ending beside it on the same word.
- Slanted: its corners rounded by the same radius.
- Round: half ellipses (`RoundArcs`), as in the Quinductor paper's figures, no longer tied to levels. Each arc's natural height
  makes a short arc about half a circle and a long one flatter; taken from the shortest up, an arc is raised to clear every arc
  nested in it and that arc's label, and to stand a label above any arc it overlaps. Why nesting is enough: with the longer arc's
  end nearer a word's middle (step 2d), a nested arc lies strictly inside the arc around it, so the ellipse can always be made to
  pass over it. Non-projective arcs still cross, as they must. `RoundArcsTests` samples 200 random projective trees on real
  layouts: no arc comes within 2 points of an arc nested in it.

**Step 2f (2026-12-03): the node inspector; the styles in the order Square, Slanted, Round.**
- In the extended context window a click on a word in the Arcs or a node in the Tree picks it (`TokenSelection`; highlighted in
  both drawings, so it stays picked across the switch); its attributes show in `TokenInspectorView` beside the drawing: id
  (its place), sentence, form, lemma, upos, xpos, deprel, head (form and place), `feats` as a group of features, then any other
  attribute by name; "Hide empty" (on) leaves out empty and `_` values. A click on it again or beside the words, or Escape, lets
  it go; the text view has no inspector. Under a concordance line the arcs don't pick (`allowsSelection` off): a click there is
  the table's. Tests: `ExtendedContextWindowTests` (a click picks, both drawings agree, the rows, letting go, empty values).

**Step 3 (2026-12-03): View > Show Tree; a hit across a boundary one sentence at a time.**
- View > Show Tree (Shift-Command-T; Option-Command-T is Hide Toolbar): the selected line's (the first of several) extended context
  window, opened on its tree. Enabled in a corpus with dependencies with a line selected. `ConcordanceViewController.showTree`;
  the window is opened by `openExtendedContextWindow(for:showing:)`, which double-click and the row menu use too.
- The window draws one sentence at a time: at first the one the hit's first matched word is in; for a hit across a boundary the
  header has "Sentence 1 of 2" and back/forward steps (only then, and not for the text). A step lets the picked word go. Print
  prints the sentence showing.
- Tests: `DependencyArcsExpansionTests` (Show Tree validated by a selected line, opening the second line's tree),
  `ExtendedContextWindowTests` (the sentence of the first match, stepping, the steps hidden for one sentence and for the text).
- A test fix on the way: `LineGroupColumnTests` waited a fixed 200 ms for the in-place line-group update, which lost the race
  under the load of the whole run (2 failures in 3 runs); it now awaits the update (`ConcordanceDocument.replayFinished`).

**Step 3b (2026-12-03): what the window opens on; the window fits what it shows.**
- Settings > Trees, "Extended context opens on: Text | Arcs | Tree" (`AppSettings.extendedContextOpensOn`, Text by default):
  what a double-click (or the row menu) opens the window on, in a corpus with dependencies; elsewhere it is the text. View >
  Show Tree opens on the tree whatever it says. The window is switched before it is shown, so it doesn't flash the text first.
- The window is sized to what it shows (`ExtendedContextDetailViewController.fittingContentSize`/`fitWindow`): 20 pt from the
  window's edges (the HIG's margin), a drawing with 12 pt of room around it in its frame, a passage set at most 640 pt wide
  (about 80 characters, for reading) and as tall as it runs; wide enough for the header's line, with the inspector beside the
  drawing when a word is picked; at least 360 x 150, and no bigger than the screen (it then scrolls). It fits when it opens,
  on the header's switch, on a sentence step and when the inspector comes or goes, keeping its top left corner (on screen),
  animated once it is visible. Once the user resizes it by hand it keeps their size: nothing fits it again
  (`sizedByUser`, set by a live resize that is not the fit's own animation).
- Tests: `ExtendedContextWindowTests` (a passage seen whole with little room left, a long one at the reading width, the
  arcs and the tree seen whole with the padding, the setting), `SettingsWindowTests` (the pane's new height).

**Step 4 (2026-12-03): export as pictures; the tree's sentence, linked to it.**
- The drawings draw on a `TreeCanvas` (`Views/TreeCanvas.swift`): `AppKitTreeCanvas` (the screen, PDF, PNG, printing) or
  `SVGTreeCanvas`, which writes paths (the arcs' label gaps as even-odd clip paths) and text as text, each piece centred where
  AppKit centres it, so another renderer's font metrics keep the words under their arcs and nodes; the system font is named
  with fallbacks (`-apple-system, 'SF Pro Text', 'Helvetica Neue', …`).
- File > Export… in the extended context window: the text as before (plain, RTF, Word); the Arcs or the Tree as PDF (vector,
  text as text), PNG (2x, on white) or SVG, the sentence showing, as printing does. CoNLL-U export was built and then dropped
  (the user, 2026-12-03). Pictures are always in the light appearance; nothing picked or hovered and no sentence strip in them
  (`drawingCopy()`, shared with Print, which now prints in the light appearance too). With "Include source information" the source
  lines stand in the picture above the drawing, laid out as the window's header shows them (11 pt, the header's grey
  as a label draws it, an opaque 0.32, not the 50% black that drawn text in the same colour would give, 2 pt apart, left-aligned with the drawing, 10 pt above it; `SourcedTreeDrawing`; the user, 2026-12-03; the first
  build had them only in the SVG's hidden `<desc>` and the Finder metadata, so a PDF or PNG looked the same either way); in SVG they are also its `<desc>`. The file's Finder metadata has them either
  way, as other exports do.
- The Tree view's sentence strip (js-treex-view's): the sentence in a line above the tree (over its middle; the tree under the
  sentence's middle when the sentence is wider), the matched words in their colours, spaces as the corpus has them. Hovering a
  word there or a node marks both. Clicking a word there picks its node (the inspector shows it) and a ring grows from the node
  and fades in a second (with Reduce Motion: it only fades); the node is scrolled into view. Only in the window
  (`showsSentence`), not in a file or on paper.
- Tests: `TreeExportTests` (SVG for every style parses and has every word and the label
  gaps, escaping, numbers and colours; PDF; PNG at 2x on white; the window's formats and its copy; the strip above the tree in
  order, `SpaceAfter=No`; hovering either side; a click in the strip picks, rings, the ring ends).

**Step 6 (2026-12-03): a dependency query drawn as a tree.**
- Engine: `QueryTree` (`QueryTree.swift`) reads the operators between neighbouring tokens (`QueryNodes` and `CQLLexer`), as
  pando reads a chain: `>`/`<` a child, `>>`/`<<` a descendant, `~` the same head (under the head the query names, anywhere in
  the chain: `o ~ a < v` is `v > o ~ a`, fixed 2026-12-03; or an unnamed head of their own), `!>`/`!<` a child relation with one end left out of the hit. Which end, as pando reads it (checked on
  UD, pando 0.4.11; the user found the first drawing wrong, 2026-12-03): the dependent ("the head without such a dependent":
  `[upos="VERB"] !> [deprel="obj"]` gives the verb alone, 2,706,100 hits), unless another dependency operator ties the
  dependent to the chain; then the head ("the dependent without such a head"): `[upos="VERB"] !> [deprel="obj"] >
  [deprel="advmod"]` is `[deprel="obj" & not parent [upos="VERB"]] > [deprel="advmod"]` (3,110 hits, the obj and the advmod),
  not "a verb without an object, with an advmod", which is `[deprel="obj"] !< [upos="VERB"] > [deprel="advmod"]` (768,152);
  `[upos="VERB"] > [deprel="nsubj"] !< [upos="NOUN"]` leaves out the noun. Operators always relate the two tokens next to
  them, so the advmod there is the obj's. The edge is labelled `without` or `not its head`; a sequence doesn't tie, a layer (`>:deps`) kept; no operator is a sequence, no
  edge. A node with two heads keeps both edges (the first places it); an edge that would close a circle is left out.
  `conditions(of:)` shortens a token's conditions for a label: its top-level `&` parts, no spaces around comparisons, a plain
  value without quotes (`upos=VERB`), `[]` as "any word", at most three lines.
- `QueryTreeView` (drawn on a `TreeCanvas`, so it exports as the other drawings do): each node its badge in its colour (the
  colours and names of the strips and the frequency columns) and its conditions under it; edges on the line between the two
  badges' centres (as in the sentence trees; the user, 2026-12-03: an edge started under the head's text pointed past the
  head), the head's lines on a box the edge passes under, each edge's label on the part of it that shows, labelled `child`, `descendant` (dashed), `without` (dashed red, the node an outline struck
  through); an unnamed head a hollow grey pill, "any head". Laid out by `DependencyTreeLayout` in query order, an unnamed
  head just before its first dependent, rows 18 pt apart. Wide and flat (the user, 2026-12-03: use the width, leave the
  height to the results): `fittingWidth` (the width of the clip view it is in) spreads the node centres out to fill it, by at
  most 2× (`maximumStretch`), so a small query doesn't fly apart. `selectedNodes` drawn ringed; `notes` a line in the node's colour under its
  conditions; a click on a pickable node (one word, always there, not left out) calls `onPick`.
- Where: (1) the Frequency and Collocation sheets, under the query strip (`QueryHitBrowser.queryTreeBox`, hidden for a query
  without a dependency operator; its frame follows the tree, up to 220 pt, and scrolls beyond); a click on a node does what a
  click in the strips does (the attribute popover; the collocation anchor); in the frequency sheet each node's counted
  attributes are its note and it is ringed. (2) The frequency results window, above the table: the same notes from the
  table's fields. (3) The concordance window, under the query field, redrawn as the query is typed (and when it is set from
  the history), up to 160 pt; View > Show Query Tree (a setting, `AppSettings.showsQueryTree`, on) shows or hides it in every
  window. `CQLQueryField.text`'s setter now calls `onChange` too.
- Tests: `QueryTreeTests` (engine: every operator both ways, chains, two heads, `~` with and without a head, negation, a
  sequence, nested relations and `::` not edges, a layer, generated names, the shortened conditions), `QueryTreeViewTests`
  (the head above its dependents in query order, nothing for a sequence, the unnamed head, a click picks a pickable node
  only, notes, SVG; the sheet with its notes and a frame that follows them, the collocation anchor picked in the tree, the
  results window, the query field as it is typed and View > Show Query Tree).
- Not done: a query tree in the New Concordance sheet (its field is the same `CQLQueryField`); relations written inside a
  token (`[... & child [...]]`) stay in its conditions rather than becoming nodes.
