# Query Language

Korpora searches with **pando**, and a query is written in pando's query language, *pando CQL*: the family of CQP and
Manatee (KonText, Sketch Engine), with dependencies added. A few examples:

| Query | Finds |
| --- | --- |
| `"house"` | the word *house* |
| `[lemma="go"]` | every form of *go* |
| `[upos="ADJ"] [upos="NOUN"]` | an adjective followed by a noun |
| `[lemma=".*ness"]` | lemmas ending in *-ness* (a quoted value is a regular expression over the whole value) |
| `[upos="VERB"] > [deprel="obj"]` | a verb and its object, wherever the object is in the sentence |
| `v:[upos="VERB"] > [deprel="obj"] ~ [deprel="nsubj"]` | a verb with an object and a subject |
| `[upos="VERB" & not child [deprel="obj"]]` | verbs without an object |

## In Korpora

- **Type the query** in the field at the top of the concordance window. As you type, the field colours the query,
  completes the corpus's attributes and their values, and draws a dependency query as a tree under the field
  (View ▸ Show Query Tree).
- **The tokens of a query are its nodes.** Each has its colour in the concordance and the trees. Name a token to refer to
  it (`v:[upos="VERB"]`).
- **Counting is in the Query menu.** pando's documentation also describes commands written after a `;` (`count by`,
  `freq by`, `coll`, `sort`), and its command line options (`--json`, `--limit`). In Korpora the commands are
  Query ▸ Frequencies…, Collocations…, Sort… and Operations…, and they count by the query's nodes. The options are
  pando's command line only.
- **Other query languages.** A query that starts with `CWB`, `MANATEE`, `PMLTQ` or `TIGER` (in capitals) is read in that
  language. Korpora searches with it, but it can't colour its nodes or count by them: those need pando CQL.

## pando’s documentation

The pages below are pando's own documentation, at the version of pando that comes with Korpora.

<!-- pages -->
