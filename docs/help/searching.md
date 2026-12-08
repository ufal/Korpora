---
title: Searching
order: 2
---

# Searching

A concordance window has its query at the top. Change it and press Return to search again; the results replace the
ones below.

## Queries

Korpora's queries are those of [pando](query-language.md), a CQL like that of CQP and Sketch Engine, with
dependencies added. In short:

| Query | Finds |
| --- | --- |
| `"house"` | the word *house* |
| `[lemma="house"]` | every form of *house* |
| `[upos="ADJ"] [lemma="house"]` | an adjective followed by *house* |
| `[upos="NOUN" & feats="Number=Plur"]` | plural nouns |
| `[form="un.*"]` | words that begin with *un* (the values are regular expressions) |
| `v:[upos="VERB"] > o:[deprel="obj"]` | a verb and its object, wherever the object is |
| `v:[upos="VERB"] > s:[deprel="nsubj"] ~ o:[deprel="obj"]` | a verb with both a subject and an object |

What the attributes are called depends on the corpus. In a UD corpus they are `form`, `lemma`, `upos`, `xpos`, `feats`
and `deprel`; the New Concordance sheet lists them under the corpus's name. Their values are explained in
[Universal Dependencies](universal-dependencies.md).

[The Query Language](query-language.md) has the full story, with pando's own tutorial and reference.

## Help while you type

- **Values**: inside quotes, Korpora offers the values the corpus has for that attribute: type `[upos="` and pick
  `NOUN` from the list. Open sets like `form` and `lemma` are left out (Settings ▸ Concordance says which).
- **Brackets and quotes** close as you type them.
- **Insert pattern** (the `</>` button beside the query) inserts a ready-made query: a sequence of words, a head and
  its dependent, a word without a dependent of some kind, and more, each with a line saying what it does.
- The query is **coloured** as you type: each word of the query has its own colour, and the hits show the words they
  matched in the same colours.

## The query tree

A query with dependencies is drawn under the field as a tree: the nodes with their names, what each must be, and how
they are related. **View ▸ Show Query Tree** shows and hides it.

![A query with a verb, its subject and its object, drawn as a tree](images/query-tree-sibling.png)

Name the nodes (`v:`, `s:`, `o:`) and they are named in the tree, in the hits, and in the frequency and collocation
windows.

## Stopping, and going back

A search of a big corpus can take a while: **Query ▸ Cancel Search** (⌘.) stops it. **Query ▸ History…** (the clock in
the toolbar) lists the queries you ran last, in any corpus; click one to run it again in this window.
