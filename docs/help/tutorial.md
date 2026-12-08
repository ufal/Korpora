---
title: "Tutorial: Verbs and Their Objects"
order: 0
---

# Tutorial: Verbs and Their Objects

Which verbs take which objects in English? This tutorial answers it with Korpora and a corpus you can download, and
on the way goes through searching, the concordance, the trees, frequencies, collocations and dispersion. It takes
about twenty minutes.

## 1. Get the corpus

You need UD English EWT, a treebank of 255,000 words of web text, with a dependency tree for every sentence.
[Getting Started](getting-started.md) says how to download it and import it (Korpora ▸ Settings ▸ Corpora, **+**,
**Import Annotated Text (CoNLL-U)…**). Call it *UD English EWT*.

## 2. A first query

Choose **File ▸ New Concordance** (⌘N). UD English EWT is in the **Corpus** menu; under it are the attributes of its
words (`form`, `lemma`, `upos`, `deprel`, …) and the properties of its texts.

![The New Concordance sheet](images/new-concordance.png)

Type `[lemma="time"]` and click **Search**. There are 558 hits: *time*, *times*, in every context. Try
`[upos="NOUN" & feats="Number=Plur"]` too: 9,947 plural nouns. Inside the quotes Korpora offers the values the
corpus has: type `[upos="` and pick one.

## 3. A verb and its object

An object needn't be next to its verb (*employ at a high level members of …*), so a sequence of words can't find all
of them. The dependency tree can: in UD, the object is a dependent of its verb with the relation `obj`. Type

```
v:[upos="VERB"] > o:[deprel="obj"]
```

into the query field and press Return. `v:` and `o:` name the two words, and `>` says that `v` is the head of `o`.

![12,221 verbs with their objects](images/concordance.png)

12,221 hits. The verbs are in blue and their objects in orange, the colours of `v` and `o` in the query and in its
tree, which is drawn under the field. The words between them are part of the hit too.

A third node makes it a whole clause. `~` says that two words have the same head, so this finds the verbs that have
both a subject and an object (6,643 hits):

```
v:[upos="VERB"] > s:[deprel="nsubj"] ~ o:[deprel="obj"]
```

![The query tree of a verb with its subject and its object](images/query-tree-sibling.png)

Go back to the verbs and objects (**Query ▸ History…** has the query) for the rest of the tutorial.

## 4. Look at a sentence

Double-click the line *You wonder if he was **manipulating** the **market** …* and click **Tree**:

![The sentence's dependency tree](images/tree.png)

*manipulating* is the head of *market*, which is its `obj`; *wonder* is the root of the sentence. Click **Arcs** for
the same tree drawn over the words in their order:

![The same sentence as arcs](images/arcs-window.png)

Click a word to see all it has: its lemma, its features, its relation. **File ▸ Export…** saves the drawing as PDF,
PNG or SVG.

## 5. Sort and look

Click **Sort** in the toolbar, choose **The hit** and **lemma**, and click **Sort**: the hits of each verb come
together, *accept* before *achieve*.

![The Sort popover](images/sort.png)

**Attributes** (the **Aa** button) shows more of each word: tick `upos` **Inline** for the match, and each word of the
hit shows its part of speech.

## 6. Count them

Which verbs and objects are the most common? Click **Frequencies** in the toolbar:

![The Frequency Distribution sheet](images/frequency-composer.png)

The query is at the top, as text and as a tree. Click `v` and choose `lemma`; click **Add…** and choose `o` and
`lemma`. Click **Count**:

![The pairs of a verb and its object, counted](images/frequencies.png)

*let me* (118 times), *thank you* (97), *do what*, *do it*: 8,348 pairs in all. The lemma of *me* is *I*. Count by `v`
alone to see the verbs that take objects most, or by `o` and `upos` to see what kind of words objects are.

## 7. Collocations

What goes with *time*? Search for `[lemma="time"]`, click **Collocations** in the toolbar, and keep the form as it is:
the lemmas five words to either side, scored by logDice.

![The Collocations sheet](images/collocation-composer.png)

![The collocates of *time*](images/collocations.png)

The words at the top are the ones most bound to *time*. In a corpus this small the function words come first; try
**Measure** MI, which favours rarer words.

## 8. Where are they?

Search for `[lemma="email"]` and click **Dispersion**:

![The hits of *email* across the corpus](images/dispersion.png)

The 125 hits are not spread through the corpus: they are bunched in a few stretches of it. A word with bars everywhere
is used by everyone; one like this belongs to a topic or a kind of text.

## 9. Keep it

Your windows are back the next time you open Korpora. **File ▸ Save…** keeps a concordance as a file, and **File ▸
Export…** saves its lines, or the frequencies or collocations, as CSV or an Excel workbook.

## Next

- [The Query Language](query-language.md): everything a query can say, with pando's tutorial and reference.
- [Dependency Queries](query/Dependency-Queries.html): heads, dependents, siblings, and what a word must *not* have.
- [Universal Dependencies](universal-dependencies.md): what `NOUN`, `obj` and `Number=Plur` mean, with examples.
