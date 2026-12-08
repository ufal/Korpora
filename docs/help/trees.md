---
title: Trees and Arcs
order: 4
---

# Trees and Arcs

In a corpus with syntax, each sentence is a dependency tree: every word depends on another one, its head, with a
relation (`nsubj`, the subject; `obj`, the object; …). Korpora draws it two ways, in the **Extended Context** window
that a double-click on a line opens.

## The tree

![The tree of a sentence, with the verb and its object of the hit](images/tree.png)

The words of the hit are in the colours of the query, and so are the edges between them. Under each word is its
relation and, if you like, more (Settings ▸ Trees, **Under each word**).

## The arcs

![The same sentence as arcs over the words](images/arcs-window.png)

The arcs keep the words in their order and draw each relation as an arc from the head to its dependent. The arcs can
be square, slanted or round (Settings ▸ Trees).

## The window

- **Text**, **Arcs**, **Tree** switch what it shows. The tree and the arcs are of the hit's sentence; the arrows go to
  the sentences before and after it.
- Click a word for all it has: its lemma, tags, features and relation, in the word inspector beside the drawing.
- **Show Concordance** brings back the concordance the hit is from.
- **File ▸ Export…** saves the drawing as PDF, PNG or SVG, or the text as plain text, RTF or Word. **File ▸ Print…**
  prints what the window shows.

Settings ▸ Trees says what the window opens on: the text, the arcs or the tree.

## Dependency queries

Queries can ask for the tree itself: `v:[upos="VERB"] > o:[deprel="obj"]` is a verb with an object, wherever the
object is in the sentence. [Dependency Queries](query/Dependency-Queries.html) has the rest, and the
**Insert pattern** button beside the query has the common ones ready.
