# A query composed graphically as well as written (research, 2026-12-03)

Status: research and a proposal, nothing built. Asked by the user (2026-12-03): today a dependency query goes text → picture
(the query tree of `docs/trees.md`, step 6). Make it go both ways, freely mixed: click a node (in the tree or in the text) to
set its attributes and values, add and remove them; on an edge set the relation, the deprel, negation; add and remove nodes.
In the spirit of the Frequency composer (`docs/frequency-composer.md`), where a click on a node opens a popover.

## What PML-TQ did

PML-TQ (UFAL) had exactly this in TrEd's PML-TQ extension; its web client never did: "only the textual representation of
queries is available" (https://ufal.mff.cuni.cz/pmltqdoc/doc/pmltq_tutorial_web_client.html; the manual,
https://ufal.mff.cuni.cz/pmltqdoc/doc/pmltq_doc.html, documents 0.7.10 and says the web client "lacks ... graphical query
builder and graphical representation of the query"). From the manual, in TrEd:

- A query is a tree of query nodes; nesting is *child* unless the edge says otherwise; relations are arrows; references
  between nodes (`$a`) are a second layer of arrows.
- Insert (or a toolbar button) adds a node: a popup asks for the relation (default child), then the node type.
- `=` and `~` add an attribute test; its name and value are "selected from a list"; an `in { }` button builds a set from an
  attribute's possible values.
- Conditions are drawn as small child nodes of their query node, folded and unfolded with `h`.
- NOT and OR are nodes of the drawing; `x` makes a node a count (`0x` = none such); a subtree dragged under NOT is negated.
- Constraints are copied and pasted to make variants.

The one screenshot there is (https://ufal.mff.cuni.cz/pmltqdoc/pmltq_tred.png, found by the user) adds:

- The text and the drawing on screen together: the query text above, the query tree below it, the result trees beside it.
  The same split as the concordance window's field with its tree.
- Each query node has a colour, and the matched nodes in the result trees have the same colours: what Korpora's node colours
  already do in the strips, the concordance and the trees.
- The query nodes are small coloured circles with only a name (`a-node $ref0`, `t-node`); the conditions are folded away
  (`h`), so the drawing shows the shape and the text shows the conditions.
- A legend for the kinds of edge (`child` black, `a/lex.rf` pink and curved): one colour per relation.
- One toolbar of node operations: Add node, NOT, AND, OR, Equality, Regexp, Name, Type, Relation, Optional, Occurrences,
  Delete node, Delete subtree. The status line says "To create an additional edge (relation), drag a start node over the
  target node": an edge is drawn by dragging.

What carries over: menus of attributes and of values taken from the data; the relation chosen when the node is added;
negation and counting as properties of a node, not as text to know. What doesn't: PML-TQ's own query language, which can
reference any node from anywhere (`$a`), so any graph is writable. pando's can't, see next.

## What pando can write (checked on UD, pando 0.4.11, 2026-12-03)

pando has two ways to write a tree, and a drawing has to come back to one of them:

1. **The chain** (`[...] > [...] < [...] ~ [...]`): each operator relates the two tokens next to it; `~` gives the two the
   same head, so one head can have several dependents. Its tokens are the hit: they are named, coloured, counted, shown.
   Any path through the tree is a chain, going down (`>`), up (`<`) and sideways (`~`) as it needs:
   - `[deprel="det"] < [deprel="obj"] < [upos="VERB"] > [deprel="nsubj"] > [deprel="det"]`: a verb, its object and subject,
     each with a determiner (62,858 hits).
   - `[deprel="det"] < [deprel="obj"] ~ [deprel="advmod"] < [upos="VERB"] > [deprel="nsubj"] > [deprel="det"]`: the same and
     an adverbial (23,813).
   - `[deprel="obj"] ~ [deprel="advmod"] < v:[upos="VERB"]` is `v:[upos="VERB"] > [deprel="obj"] ~ [deprel="advmod"]`
     (420,929 both).

   But every token has at most two neighbours, and only the ends of a run of `~` have a free one. So some trees of hit
   nodes **can't be written**: a verb with a head of its own and two dependents that each have a dependent (`P > V`,
   `V > A > C`, `V > B > D`). V needs three neighbours in the chain, and siblings `A ~ B` leave V only one.
2. **Restrictions** inside a token (`[upos="VERB" & child [deprel="obj" & child [upos="DET"]] & not child [deprel="nsubj"]]`,
   also `parent`, `ancestor`, `descendant`, `sibling`, `count(child [...]) >= 2`): any tree, any depth, negation and counts,
   PML-TQ's notation. But its nodes are conditions, not part of the hit: they can't be named
   (`[upos="VERB" & child o:[deprel="obj"]]` is refused: "unknown name 'o'"), coloured, counted by, or shown as matched.

So in a drawing there are two kinds of node, and the user sees which is which:

- **hit nodes**: the chain's tokens, filled badges as today;
- **condition nodes**: inside a restriction, drawn lighter (an outline, dashed edges), with `not` and `count ≥ n` as their
  marks.

A shape the chain can't hold is offered as a condition ("add as a condition"), or the edit says why it can't be made.
**An ask for Maarten** would remove the limit: a way to relate two named tokens wherever they are in the chain, as
PML-TQ's `$a` does, for example `[deprel="obj" & parent v]` or `:: v > o` meaning a dependency rather than word order
(`::` `<`/`>` compare positions today). Then every tree of hit nodes is writable as a list of tokens and their edges.

## The approach: the text is the one truth

The query stays a text in the query field. A graphical edit is a **text edit**: it changes the smallest piece of the text
that does it (a value inside its quotes, one `& attr="value"` added at the end of a token, one operator replaced, one token
inserted after another with its operator), and the tree is drawn again from the new text, as it already is while typing.
So:

- the two never get out of step, there is no second model to keep in sync;
- whatever the user wrote by hand (spacing, order, comments, an `|` or a regex the drawing can't edit) stays as it was;
- undo is the field's own undo, ⌘Z takes back a graphical edit too;
- anything the picture can't edit stays editable as text, shown read-only on the node ("+2 more" today).

## What the picture would let the user do

- **Node** (a click on a badge, as today in the sheets, or on a token in the text): a popover with its conditions as rows,
  attribute ▸ operator (`=`, `!=`, regex) ▸ value, each value with the corpus's values as completion (the query field's
  value completion, 0.6, and the frequency composer's attribute menu); `+` adds a row, `−` removes one; its name. Rows the
  popover can't represent (an `|`, brackets, a function) are one read-only line "edit in the text".
- **Add a node** from a node: dependent, head, same head, or (for the condition kind) "with a dependent" / "without a
  dependent". A small `+` handle on a hovered badge, as in mind-map tools.
- **Edge** (a click on its line or label): child / descendant, negated or not; the dependent's `deprel` (in UD the relation
  label is an attribute of the dependent, so the edge popover edits that one condition of the dependent token: the drawing
  shows it as the edge's label, the text keeps it in the token); a layer (`>:deps`) where the corpus has one.
- **Drag** a node onto another to make it its dependent (TrEd's way of drawing an edge); refused, with the reason, where the
  chain can't hold the result.
- **Remove** a node: with its subtree, or with its dependents re-attached to its head.
- Hit nodes ↔ condition nodes: turn a condition into a hit node (and back) when the chain can hold it.

## What it takes

From the parts there are (`CQLLexer`, `QueryNodes` with each token's range, `QueryTree`, `QueryTreeView` with clicks on
nodes, the frequency composer's attribute popover, value completion from the corpus):

1. **Conditions with their ranges** (engine): each token's top-level `&` parts parsed into attribute, operator, value,
   with the ranges of each, plus restrictions as nested trees. `QueryTree.conditions(of:)` already splits on `&` for labels;
   this is that, made exact. Medium; well testable.
2. **Text edits** (engine): set a value, add or remove a condition, change an operator, insert a token with its operator,
   remove a token, each returning the new text and the range changed; round-trip tests (edit, read back, compare the tree).
   Medium.
3. **Writing a shape** (engine): for an added node, where in the chain it goes and with which operator; whether the chain can
   hold the tree at all (a search over the ways to walk it, fine for the few nodes of a query). Rewriting the order of a
   chain loses the user's own order, so an edit that would need it is offered as a condition instead. Medium, the part with
   the real thinking.
4. **Restrictions in the tree** (engine and view): `QueryTree` reads `child [...]`, `not child`, `count(...)` into condition
   nodes; the view draws them lighter. Medium. Useful on its own: the step 6 tree doesn't show restrictions today.
5. **The popovers and handles** (app): on the concordance window's tree (under the field, already live while typing) first,
   then the sheets. The largest part, and the one to try by hand.
6. **A fix found while checking** (step 6, done 2026-12-03): `[deprel="obj"] ~ [deprel="advmod"] < v:[upos="VERB"]` was
   drawn with an unnamed head over the two and `v` as a second head of `advmod`; pando gives `v` as the head of both (same
   hits as `v > obj ~ advmod`). `QueryTree` now reads `~` after the other operators, so a pair takes the head either of its
   two gets anywhere in the chain, passed along a run (`s ~ o ~ a < v`).

A first version worth trying: 1, 2 and 5 for hit nodes only (edit conditions, edge relation and deprel, add a dependent at
the end of a chain, remove a node), in the concordance window. Then 3 and 4.

## Open questions

- Is the chain's limit acceptable in practice, or worth the ask to Maarten first?
- Condition nodes in the first version, or hit nodes only?
- Sequence (word order) between tokens isn't drawn today; should the picture show it (a thin line along the bottom), or stay
  about dependencies and leave order to the text?
