---
title: Frequencies
order: 5
---

# Frequencies

**Frequencies…** counts the hits by what they are: which verbs, which objects, which pairs of the two. It is pando's
`count by`, put together with the mouse.

![The Frequency Distribution sheet](images/frequency-composer.png)

1. Click a node in the query, in its tree, or in the hit shown below it, and pick the attribute to count (its
   `lemma`, its `form`, its `upos`, …). Each one is a row of the **Count** table.
2. Add as many as you like with **Add…**: the table counts each combination. **Ignore case** counts *The* with *the*.
3. **Min. frequency** leaves out what is rarer. Click **Count**.

The arrows of **Hit** go through the hits, to see what each node is in a real example.

## The results

![The verbs and their objects, counted by lemma](images/frequencies.png)

A window with a row for each value or combination: how many hits, the share of all hits, and the frequency per
million words. Click a column to sort by it; **Chart** shows the counts as bars.

**Show Concordance** brings back the concordance the counts are from, and **File ▸ Export…** saves the table as CSV,
tab-separated text or an Excel workbook.
