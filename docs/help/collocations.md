---
title: Collocations
order: 6
---

# Collocations

**Collocations…** finds the words that go with the hits more often than chance would have it, near them in the text:
the collocates of a word.

![The Collocations sheet](images/collocation-composer.png)

- **Around**: the whole match, or, when you click a node of the query, that one word.
- **Attribute**: what is counted: the word, its lemma, …
- **Measure**: how the collocates are scored: logDice (the default, comparable between corpora), MI, MI3, T-score,
  log-likelihood or Dice.
- **Window**: how far from the match to look, to the left (negative) and to the right.
- **Min. word frequency** and **Min. collocation frequency** leave out what is too rare to say much: words seen
  fewer times in the corpus, or fewer times near the hits. **Max. items** is the length of the list.

![The collocates of *time*](images/collocations.png)

The window lists each collocate with its frequency in the corpus, how often it is near the hits, and its score. Click
a column to sort by it; **Chart** draws the scores. **File ▸ Export…** saves the table as CSV, tab-separated text or
an Excel workbook.
