# Nodes in the concordance: colours, attributes per part, a metadata pop-up (design and built, 2026-12-02)

Issues #13 (highlight nodes separately), #14 (drop-down for the metadata attribute) and #16 (concordance format).
Baseline from the user: the per-node colouring of the frequency composer (docs/frequency-composer.md) looks and works well;
the concordance should do the same. The email and screenshots from Saša that #13 cites are not in the repo: the points
below are taken from the issues' text and should be checked against them.

## What the composer has that the concordance lacks

A pando hit can be several tokens joined by a dependency, in any order in the sentence. The composer names the tokens of
the query (`QueryNodes`), draws each as a coloured span with a badge, and colours the word each node matched in the hit.
The concordance draws the whole match column in one colour and knows nothing of nodes: `KWICToken.isMatch` says only
"matched or a gap word".

## Decisions

1. **A token knows its node.** `KWICToken.node: Int?` is the index of the query's node (`QueryNodes.nodes`) the token
   matched, nil for a gap word, a context word or a hit that can't be mapped. pando lists a hit's `tokens` in query order, so
   the i-th listed token is node i. That only holds when the hit lists as many tokens as the query has nodes (no repeat or
   optional marks, which the composer also refuses to pick): otherwise every node is nil, the match is drawn as before,
   nothing is guessed.
2. **Colours only where they say something.** The per-node colours apply when the query has **two or more** nodes; a
   one-token query keeps the match colour of the settings (a blue word on its own tells nothing and would ignore the user's
   colour). The colour of node i is `NodeColors.color(at: i)`, as in the composer. Colour is never the only cue: the word's
   tooltip names the node ("node a"), as the composer's badge does.
3. **Old and new are a setting** (the issue asks for it): Settings > Concordance, "Colour the words of each node" (on by
   default, because the user prefers it). Off: the match column is drawn as it was.
4. **During query composition**: the query field tints each node's bracket in its colour (a light background, so the
   syntax colours stay readable) under the same rule and setting. The text is not changed (no names are shown or inserted).
5. **Attributes per part (#16).** Today one pair of lists (inline, on hover) applies to every word. It becomes a small model,
   `AttributeDisplay`: the **match** lists (what is stored today, so saved documents read as before), optional lists for the
   **context** (left and right), and optional lists per **node**. A part without lists of its own **follows** the match
   ("both can be switched off, so the whole match is the same, and the context follows the match"): the default, and what
   every existing document does. A node's lists apply to the word that node matched; gap words use the match lists.
   Everything fetched is the union of the lists (`attributesToFetch`).
6. **The Attributes popover** gets an "Edit for" pop-up (Match, Context, ● a, ● b ...; the nodes only when the query has
   two or more) with a "Same as the match" checkbox for every target but the match, over the same attribute grid as now.
   The structural-attribute radios stay (see 7).
   There is no Apply button: a change is handed to the window 200 ms after the last click (and when the popover closes), as a
   Mac popover does.
7. **Metadata attribute pop-up (#14).** A pop-up in the bottom bar of the concordance window, like the composer's "Text or
   document property" list: None and every structural attribute of the corpus. It sets the same
   `structuralAttributeToShow` as the radios in the popover. **One attribute only**: several would mean several columns and
   a column per attribute to sort by; the issue marks it as a question, and the answer for now is no (not hard to add: the
   column machinery is per attribute already).
8. **Export** keeps its single "inline attributes" switch and uses the match lists for all three parts (what it did).

## Order of work

1. Engine: `KWICToken.node`, the mapping in `PandoConcordance`; tests against pando.
2. #14, the pop-up (independent).
3. #13: colours in the match column and the query field, the setting.
4. #16: `AttributeDisplay`, the formatter, the popover, persistence.

## Not doing

- Colours in printing/PDF of the table beyond what its own drawing gives.
- Several metadata columns.
- Offsets from a node.

## Built (2026-12-02)

- **Engine:** `KWICToken.node`; `PandoConcordance` maps a hit's listed tokens to nodes when there are as many as the query has
  (plain pando-CQL, no repeat marks, no position twice), else nil. Tests: `HitNodesTests` (a subject before its verb is node 1;
  a repeat mark gives none; one token is node 0).
- **#14:** the "Metadata" pop-up in the status row of the concordance window (`ConcordanceViewController.updateMetadataMenu`,
  `metadataChosen`): None and every structural attribute of the corpus, hidden for a corpus without any, kept in step with the
  radios of the Attributes popover. One attribute, as decided.
- **#13:** Settings > Appearance, "Colour each token of a query separately" (`AppSettings.coloursQueryNodes`, on by default).
  The match column draws a node's word in `NodeColors.color(at:)` and its tooltip starts with "node a"; the query field tints
  each token (`CQLQueryField.nodeTints`, a 20% background) while typing. Queries of two or more tokens only. Not drawn in printing
  (the print header keeps the plain syntax colours), and the field re-tints on the next edit after the setting changes.
- **#16:** `AttributeDisplay`/`AttributePlacement` (match, optional context, optional per node). The document keeps its two
  match lists as they were and adds `contextAttributes` and `nodeAttributes` (optional keys of the saved file, no new format
  version: an older document follows the match everywhere). The Attributes popover has an "Edit for" pop-up (Match, Context,
  Node a ...) and a "Same as the match" checkbox. Tests: `AttributeDisplayTests`, `NodeColouringTests`.
- **Not tried by eye yet:** the colours in a real concordance window, the pop-up's room in a narrow window, the popover with
  several nodes. Export still uses the match's inline list for every part.
- **Extended context** (the inline paragraph and the window) draws the match the same way: `ConcordanceDocument.extendedContext(at:)`
  also asks the engine for the hit's tokens (`hitNodes`) and returns which word of the match is which node
  (`ExtendedContextText.matchNodes`); `KWICCellView.styledMatch` colours them, a word between the nodes is plain. Tooltips ("node a")
  are not there (the text is one field). Tests: `ExtendedContextNodeColouringTests`.
- **Attributes on the context words** (built 2026-12-02, with pando's `fragment` option; before that the Context choice was there and
  saved but drew nothing, since a hit's `context` is plain words). With `"fragment": true` each hit also carries its context as XML,
  `<s id="s-2"><tok id="w-21" lemma="librarian" upos="NOUN" head="w-25">librarian</tok> ...</s>`. The C API reads the option in the pinned
  a7dbe56 (v0.4.4) as well as in v0.4.11. What a probe against the real build showed (and `build_fragment` in pando's `query_json.cpp`
  confirms): one `tok` per corpus position, from the first left-context token to the last right one, in order - a window across a
  sentence boundary gives several `<s>`; the word is the element's text, other asked-for attributes are XML attributes, left out when
  empty or "_"; `id` is the corpus's own `id` attribute when it has one, else `w-<position+1>`, so tokens are matched **by order, not
  id**; `head` (a token id) is always there in a corpus with dependencies; values escaped `&amp; &lt; &gt; &quot;`. A negative `context`
  gives an empty fragment (the engine always sends a count). Cost on full UD, 751 hits of `[lemma="house"]`, `context` 20, 6 attributes:
  3.3 MB of XML, 42 ms in pando against 5 ms without (warm).
  How it is used: `PandoFragment` (KorporaEngine) parses it and checks the words against `context.left`/`right`, so a mismatch gives no
  attributes rather than wrong ones. *Windowed* view: `kwicLines` adds `fragment` to the hit page only when `secondaryAttributes` is
  non-empty. *Loaded* view (up to 100,000 hits): loading the fragment for every hit would be hundreds of MB, so the hits are loaded
  without it and `kwicLines` reads the context attributes of the rows asked for (`loadContextAttributes`, cached per line until the lines
  load again). A loaded line's index is its offset in pando's order, which doesn't change once loaded; neighbouring lines are read in one
  call, scattered ones (after an in-memory sort) one call each - about 2.5-4 ms apiece on UD, so 0.5-0.8 s for a 200-row chunk, against
  ~10 ms for 200 neighbours. The app needed no change beyond removing the popover's "can't yet" note: `ConcordanceViewController` already
  draws `display.effectiveContext` on the left/right tokens. Tests: `ContextAttributesTests`, `PandoFragmentTests`.
  Not done yet: the sort by an attribute of the left/right word (`sortKey` still refuses it; pando's own sort already can, through
  `pandoSort`, on a big result) - it needs the attributes of every loaded line, i.e. the fragment for all of them, or pando's sort of the
  loaded set; export still uses the match's inline list for every part.
  Also seen upstream: `kwic_view` (KonText's lines, with `ctxattrs`) exists in pando 0.4.11 but only in the HTTP API, not read by
  `pando_ffi.cpp` (checked at 2e9dd54, 2026-11-12, the newest commit then) - no longer needed for this.

