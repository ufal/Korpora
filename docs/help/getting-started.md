---
title: Getting Started
order: 1
---

# Getting Started

Korpora searches corpora that it has indexed: you give it annotated text once, it builds an index, and from then on
the corpus is in the list of every new concordance. It reads text annotated in
[CoNLL-U](https://universaldependencies.org/format.html), the format of the Universal Dependencies treebanks: each
word with its lemma, part of speech, features, and its place in the dependency tree of the sentence.

## Get a corpus

Any CoNLL-U file will do. The examples in this help use **UD English EWT**, a treebank of about 255,000 words of web
text (blogs, e-mails, reviews, answers), free to download:

1. Go to [github.com/UniversalDependencies/UD_English-EWT](https://github.com/UniversalDependencies/UD_English-EWT).
2. Click **Code ▸ Download ZIP**, and open the ZIP in the Finder. The corpus is the three `.conllu` files in it
   (`en_ewt-ud-train`, `-dev` and `-test`).

The other treebanks are at [universaldependencies.org](https://universaldependencies.org), more than 300 of them in
more than 150 languages.

## Import it

1. Choose **Korpora ▸ Settings…** (⌘,) and click **Corpora**.
2. Click **+** under the list and choose **Import Annotated Text (CoNLL-U)…**.
3. Pick the folder or the `.conllu` files, give the corpus a name (*UD English EWT*), and click **Import**.

Korpora builds the index, which takes a few seconds for EWT, and the corpus appears in the list. You can also drop
`.conllu` files on Korpora's icon in the Dock.

![Settings, Corpora: the corpora Korpora has built](images/settings-corpora.png)

The list shows each corpus's size and where it is kept. Click a selected corpus's name, or press Return, to rename
it; drag the corpora to put them in order (the first is the one a new concordance starts with). **Add Index Folder…**
adds an index that is already built (by `pando-index`, outside Korpora) without copying it.

Corpora are big. They are kept in your Library unless you choose another folder (**Choose…**), for example on an
external disk.

## Your first search

Choose **File ▸ New Window** (⌘N), or **New Tab** (⌘T) for a tab of the window in front. In the sheet, pick the corpus, type a query and click **Search**:

![The New Concordance sheet](images/new-concordance.png)

A query in brackets describes a word: `[lemma="house"]` finds every form of *house*, `[upos="ADJ"] [lemma="house"]`
an adjective followed by it. [Searching](searching.md) tells more, and [the tutorial](tutorial.md) goes through a
whole session.
