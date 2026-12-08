---
title: The Concordance Window
order: 3
---

# The Concordance Window

Each search is a window: the query, the number of hits, and a line for every hit, with the words it matched in the
middle and its context on either side (KWIC: *key word in context*).

![A concordance of verbs and their objects](images/concordance.png)

The words of the hit are in the colours of the query's words. A hit can span words that are not next to each other
(a verb and its object, with a few words between them): the middle column then shows the stretch from its first word
to its last, cut short with *…* when it is long.

## Windows and tabs

Each concordance is a window or a tab, as pages are in Safari. **File ▸ New Window** (⌘N) opens a new concordance in
a window of its own, **File ▸ New Tab** (⌘T), or the **+** at the end of the tab bar, in a tab of the window in
front. Drag a tab out of the tab bar to make it a window, or onto another window's tab bar to move it there.

The **Window** menu lists the windows: the concordance windows, under the tab each one shows, and the Frequencies,
Collocations, Dispersion and Extended Context windows. It also moves a tab to a window of its own (**Move Tab to New
Window**) and puts all the concordance windows together as tabs of one (**Merge All Windows**). **View ▸ Show All
Tabs** (⇧⌘\\) shows the tabs of a window side by side, to pick one.

## The toolbar

| Button | Query menu | What it does |
| --- | --- | --- |
| History | History… | the queries you ran last |
| Sort | Sort… | sorts the lines (below) |
| Shuffle | Shuffle | puts the lines in random order |
| Sample | Sample… | keeps a random sample of so many lines |
| Context | Context… | how many words to show to the left and right |
| Attributes | Attributes… | what to show with each word (below) |
| View | | **KWIC**, the hit in the middle, or **Sentence**, each line as one sentence |
| Collocations | Collocations… | [the words that go with the hit](collocations.md) |
| Frequencies | Frequencies… | [counts of the hits by their attributes](frequencies.md) |
| Dispersion | Dispersion | [where in the corpus the hits are](dispersion.md) |
| Operations | Operations… | what is applied now (a sort, a sample, line groups), each with a button to remove it |

**View ▸ Customize Toolbar…** puts the buttons you use where you want them.

## Sorting

![The Sort popover](images/sort.png)

Sort by **the hit**, **the words to the left** or **the words to the right**, by an attribute (the word, its lemma,
its part of speech, …). **Ignore case** puts *The* with *the*; **By word ending** sorts by the end of each word, to
put together, for example, the words ending in *-ness*.

Clicking the **Left**, **Match** or **Right** column header sorts by that part too, and a second click reverses it.

A result of up to 100,000 hits (Settings ▸ Concordance) is sorted in memory with every option, in the alphabetical
order of its language. pando sorts a bigger one itself, by one key and in the order of the characters' codes.

## What each word shows

![The Attributes popover](images/attributes.png)

**Attributes…** says what to show of each word besides its form: tick an attribute **Inline** to see it after each
word (*killed/VERB*), or **On Hover** to see it in a tooltip. **Edit for** chooses the words it applies to: the
match, the context, or one node of the query.

**Structural**, or the **Metadata** menu above the lines, adds a column with a property of the text each hit is in (its
genre, its document, its sentence id); click its header to sort by it.

## A line's context

Double-click a line, or choose **Extended Context…** from its menu (Control-click), for a window with the passage
around the hit, the arcs of its sentence and its dependency tree: see [Trees](trees.md). **View ▸ Show Tree** (⇧⌘T)
opens it on the tree.

Settings ▸ Concordance can make a line open in place instead (**Inline**), and can show a sentence's dependency arcs
right under its line, with a disclosure triangle on each line:

![A line opened on its dependency arcs](images/arcs-under-line.png)

## Line groups

Select lines, Control-click them and choose **Assign to Line Group** to mark them as one of nine groups: good and bad
examples, say, or the senses of a word. The groups show in a column of their own, and **Operations** says how many
lines each has and clears them.

## Copying a line

Control-click a line and choose **Copy**, for a mail or a document. **File ▸ Export…** saves them all (see
[Saving and Exporting](saving-and-exporting.md)).
