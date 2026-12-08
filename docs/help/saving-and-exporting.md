---
title: Saving, Exporting and Printing
order: 9
---

# Saving, Exporting and Printing

## Concordances are documents

A concordance window is a document, as in Pages or TextEdit: its corpus, its query, the sort, sample and line groups
applied to it, what its columns show, and its frequency, collocation and dispersion windows.

Korpora keeps them for you. Quit with windows open and they are back at the next launch, with their results made
again, as long as **Close windows when quitting an application** is off in System Settings ▸ Desktop & Dock.

**File ▸ Save…** (⌘S) saves a concordance as a file (`.corpconc`), to open later or to send to someone who has the
same corpus. **Duplicate**, **Rename…**, **Move To…** and **Revert to Saved** work as in any Mac app. A saved
concordance keeps the query, not the hits: opening it searches again.

## Export

**File ▸ Export…** (⌘E) saves what the front window shows, in a format for other apps:

| Window | Formats |
| --- | --- |
| Concordance | CSV, tab-separated text, Excel workbook |
| Frequencies, Collocations | CSV, tab-separated text, Excel workbook |
| Extended Context: the text | plain text, RTF, Word |
| Extended Context: the arcs or the tree | PDF, PNG, SVG |

**Include Source Information** puts the corpus, the query and the number of hits at the top of the file (a sheet of
its own in a workbook); either way they are in the file's Get Info, under *Where from*. **Include Inline Attributes**
exports the attributes shown after each word, too.

An Excel workbook holds about a million lines: Korpora asks before leaving the rest out.

## Print

**File ▸ Print…** (⌘P) prints the front window: the concordance, the table or chart of frequencies or collocations,
the dispersion plot, or the passage, arcs or tree of an extended context. **PDF ▸ Save as PDF** in the print panel
makes a PDF of it.
