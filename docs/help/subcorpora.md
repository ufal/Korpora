---
title: Subcorpora
order: 8
---

# Subcorpora

A subcorpus is a part of a corpus, chosen by the properties of its texts: only the reviews, only the texts of one
genre or one century. Searches in it see that part only, and so do its frequencies, collocations and dispersion.

## Making one

1. Choose **File ▸ New Window** (⌘N) or **New Tab** (⌘T), pick the corpus, and choose **New Subcorpus…** from the **Subcorpus** menu.
2. Give it a name, and choose the **Part of the text** whose properties to pick from (a document, a text, a
   paragraph, …).
3. Choose a property, and tick the values you want. The most frequent values are listed; type in the search field to
   find the others.

Values of one property are alternatives: the reviews **or** the e-mails. Values of different properties must all
hold: English **and** 21st century. What you picked is said in words under the list as you go. Click **Create**.

Korpora keeps the subcorpus for that corpus, in the **Subcorpus** menu from then on: pick it there for a new
concordance, or **Whole Corpus** for all of it.

Which properties a corpus has depends on how it was made. The New Concordance sheet lists them under **Text
properties**: in UD English EWT, for example, `doc` has `id`, `lang` and `langcode`, and `s` (the sentence) has its
`sent_id`.
