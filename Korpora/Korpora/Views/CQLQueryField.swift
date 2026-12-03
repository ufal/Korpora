import Cocoa
import KorporaEngine

/// A CQL query editor: an auto-growing, syntax-colored, completion-capable
/// text field. Used both in the "new concordance" sheet and in a document
/// window's persistent query bar.
///
/// Completion covers the CQL *language* and the corpus *schema* - keywords,
/// comparison operators, and both positional and structural attribute
/// names - depending on where the caret is (Phase 6.8; see
/// `CQLCompletionContext`). Brackets and quotes also auto-close, with the
/// caret left between them (`CQLAutoPairing`).
///
/// Inside quotes it offers the corpus's own values of that attribute, most frequent first (`CQLValues`).
///
/// Without a `completionProvider` it still completes keywords and
/// operators and still auto-pairs, so a field with no corpus context is
/// fully functional - it just can't offer attribute names.
final class CQLQueryField: NSView {
    /// Supplies language and attribute-name candidates for one corpus. Set
    /// by whichever controller owns this field and knows which corpus is
    /// being queried; nil means no attribute names.
    var completionProvider: CQLCompletionProvider? {
        didSet {
            // Values come a moment after the quote the first time: show them then, if the caret is still there.
            completionProvider?.onValuesLoaded = { [weak self] in self?.textView.autoCompleteIfUseful() }
        }
    }

    private static let minHeight: CGFloat = 22
    private static let maxHeight: CGFloat = 160

    private let scrollView = NSScrollView()
    // Not `private` - callers need it to wire this view into a key-view
    // loop (`nextKeyView`) and to call `focus()`'s `makeFirstResponder`.
    // `CQLQueryField` itself never accepts first responder (NSView's
    // default, unchanged) - only this nested text view actually edits.
    let textView: InternalTextView

    var text: String {
        get { textView.string }
        set { textView.string = newValue; recolor(); invalidateHeight(); onChange?() }
    }

    /// Called when the user presses Enter (without Shift) to run the query.
    var onSubmit: (() -> Void)?
    /// Called after every edit, and when `text` is set, so an owner can e.g. enable/disable a Search button.
    var onChange: (() -> Void)?

    private var heightConstraint: NSLayoutConstraint!

    /// Inserts a `CQLPattern` template at the caret (replacing the selection) and puts the caret
    /// where the template marks it.
    func insertPattern(_ template: String) {
        let pattern = CQLPattern(title: "", template: template, detail: "")
        let (text, offset) = pattern.insertion
        let range = textView.selectedRange()
        textView.insertText(text, replacementRange: range)
        textView.setSelectedRange(NSRange(location: range.location + offset, length: 0))
        window?.makeFirstResponder(textView)
        onChange?()
    }

    /// Focuses the actual editable text view - nothing does this
    /// automatically just because this view is on screen (a custom
    /// composite view like this one isn't a standard control, so neither
    /// AppKit's initial-first-responder heuristics nor its auto-generated
    /// Tab key-view loop reliably reach into it on their own; see
    /// `NewConcordanceSheetController.viewDidAppear`/`loadView`, which call
    /// this and wire `nextKeyView` explicitly rather than relying on that).
    @discardableResult
    func focus() -> Bool {
        window?.makeFirstResponder(textView) ?? false
    }

    override init(frame frameRect: NSRect) {
        textView = InternalTextView()
        super.init(frame: frameRect)
        setUp()
    }

    required init?(coder: NSCoder) {
        textView = InternalTextView()
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        textView.delegate = self
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = NSSize(width: 4, height: 3)
        textView.onSubmit = { [weak self] in self?.onSubmit?() }
        // A bare `NSTextView()` starts with a zero frame and no resizing
        // behavior - `NSTextView.scrollableTextView()` normally sets this
        // up. Without it the view stayed 0 pt wide on macOS 15: keystrokes
        // reached the text storage (query history recorded them) but
        // nothing was drawn. macOS 27, where the app was developed, happens
        // to size the document view anyway, which hid the omission.
        textView.minSize = NSSize(width: 0, height: Self.minHeight)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .lineBorder
        scrollView.drawsBackground = true

        addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        heightConstraint = heightAnchor.constraint(equalToConstant: Self.minHeight)
        heightConstraint.isActive = true
    }

    private func invalidateHeight() {
        guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
        layoutManager.ensureLayout(for: container)
        let used = layoutManager.usedRect(for: container)
        let target = min(max(used.height + textView.textContainerInset.height * 2, Self.minHeight), Self.maxHeight)
        heightConstraint.constant = target
    }

    private func recolor() {
        let text = textView.string
        let storage = textView.textStorage!
        let full = NSRange(location: 0, length: (text as NSString).length)
        storage.beginEditing()
        storage.removeAttribute(.foregroundColor, range: full)
        storage.removeAttribute(.backgroundColor, range: full)
        storage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: full)
        Self.applyColors(to: storage, text: text)
        for run in Self.nodeTints(for: text) { storage.addAttribute(.backgroundColor, value: run.color, range: run.range) }
        storage.endEditing()
    }

    /// The same CQL syntax coloring `recolor()` applies live, factored out
    /// so a non-editable rendering (e.g. `ConcordanceViewController
    /// .printWindowContents`'s printed/PDF'd page header) can match it exactly
    /// without needing a real `NSTextView` to hang it off of.
    static func syntaxColoredAttributedString(for query: String, font: NSFont) -> NSAttributedString {
        let storage = NSTextStorage(
            string: query, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        applyColors(to: storage, text: query)
        return storage
    }

    /// The colours, from what each piece of the query is (`CQLLexer`): values red, scoping words and the relations
    /// written inside a token purple, operators and arrows orange, region tags teal. A word inside a quoted value is
    /// a value, not a keyword.
    static func colorRuns(for text: String) -> [(range: NSRange, color: NSColor)] {
        let ns = text as NSString
        let tokens = CQLLexer.tokens(in: text)
        var runs: [(NSRange, NSColor)] = []
        for (index, token) in tokens.enumerated() {
            switch token.kind {
            case .string, .regex:
                runs.append((token.range, .systemRed))
            case .identifier:
                let word = ns.substring(with: token.range)
                let beforeBracket = index + 1 < tokens.count && tokens[index + 1].kind == .openBracket
                if CQLLexer.regionKeywords.contains(word) || (beforeBracket && CQLLexer.restrictionWords.contains(word)) {
                    runs.append((token.range, .systemPurple))
                }
            case .comparison, .arrow, .negation, .doubleColon, .assignment:
                runs.append((token.range, .systemOrange))
            case .regionTag:
                runs.append((token.range, .systemTeal))
            default:
                break
            }
        }
        return runs
    }

    /// A light tint behind each token of a query of two or more, in the colour its word gets in the results
    /// (docs/concordance-nodes.md); none when the setting is off.
    static func nodeTints(for text: String, enabled: Bool = AppSettings.shared.coloursQueryNodes) -> [(range: NSRange, color: NSColor)] {
        guard enabled else { return [] }
        let nodes = QueryNodes(text)
        guard nodes.unsupportedReason == nil, nodes.nodes.count >= 2 else { return [] }
        return nodes.nodes.map { ($0.range, NodeColors.color(at: $0.index).withAlphaComponent(0.2)) }
    }

    private static func applyColors(to storage: NSTextStorage, text: String) {
        for run in colorRuns(for: text) { storage.addAttribute(.foregroundColor, value: run.color, range: run.range) }
    }

    /// Text view subclass so Enter/Shift-Enter and completion can be intercepted
    /// without a separate delegate round-trip for every keystroke.
    /// Not `private` - `textView`'s own declared type must be at least as
    /// visible as that (now internal) property itself.
    final class InternalTextView: NSTextView {
        var onSubmit: (() -> Void)?

        /// Whether the last edit was text going *in*. Completion pops up
        /// only on insertion: firing it on backspace fights the user, who
        /// is deleting precisely because they don't want the suggestion.
        private var lastEditWasInsertion = false
        /// Set while AppKit is inserting a chosen completion. That edit
        /// also lands in `textDidChange`, so without this the popup would
        /// immediately reopen on top of the completion it just accepted.
        private var isInsertingCompletion = false
        /// Set while an auto-paired `[]`/`""`/… goes in. `NSTextView` fires
        /// `textDidChange` synchronously *inside* `super.insertText`, before
        /// the caret has been moved back between the two halves - so a
        /// completion check at that moment sees the caret after `[]`,
        /// outside any bracket, and offered keywords (`within`) instead of
        /// attribute names. `insertText` runs the check itself once the
        /// caret is in place.
        private var isAutoPairing = false
        /// Set while `autoCompleteIfUseful` opens the popup, as opposed to
        /// the user asking for completion (Escape/F5). See `completions`.
        private var isAutoTriggered = false
        /// Where the opener of the pair this field just closed is: backspace right after it takes both halves. Any
        /// other empty pair (one typed, or left from before) loses one character, like any text.
        private(set) var autoPairOpener: Int?
        /// Whether brackets and quotes close themselves (Settings > Concordance).
        var closesBrackets: () -> Bool = { AppSettings.shared.closesQueryBrackets }

        /// Inside quotes, the value typed so far is what a completion replaces, whatever it has in it (`nsubj:pa`).
        override var rangeForUserCompletion: NSRange {
            let selection = selectedRange()
            if selection.length == 0, let range = CQLCompletionContext.valueRange(text: string, caret: selection.location) {
                return range
            }
            return super.rangeForUserCompletion
        }

        override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
            super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
            // Moving out of the pair forgets it.
            if let opener = autoPairOpener, selectedRange().location <= opener { autoPairOpener = nil }
        }

        override func insertNewline(_ sender: Any?) {
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                super.insertNewline(sender)
            } else {
                onSubmit?()
            }
        }

        override func completions(forPartialWordRange charRange: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String]? {
            // By default AppKit preselects - and provisionally *inserts* -
            // the first candidate as soon as the popup opens. For a popup
            // that opens by itself while typing, that means typing `[`
            // wrote out the alphabetically first attribute (`afun`,
            // `attr2`, …). -1 ("no selection", per NSTextView.h) keeps the
            // automatic popup a suggestion only; an explicit request keeps
            // the default.
            if isAutoTriggered { index?.pointee = -1 }
            return candidates(forPartialWordRange: charRange)
        }

        /// The single source of candidates, shared by AppKit's completion
        /// callback and the auto-trigger below - so "would a popup show
        /// anything?" and "what does it show?" can never disagree.
        func candidates(forPartialWordRange charRange: NSRange) -> [String]? {
            let context = CQLCompletionContext.at(text: string, partialWordRange: charRange)
            if let provider = (delegate as? CQLQueryField)?.completionProvider {
                // Only a condition after `::` refers to the names the user gave to tokens.
                var nodeNames: [String] = []
                if case .globalCondition = context { nodeNames = QueryNodes(string).nodes.compactMap(\.userName) }
                return provider.candidates(for: context, nodeNames: nodeNames)
            }
            // No corpus, so no attribute names - but the language half
            // needs nothing from a corpus and still works.
            switch context {
            case .keyword(let prefix):
                return CQLCompletionProvider.matching(
                    CQLCompletionProvider.regionKeywords + CQLCompletionProvider.dependencyArrows, prefix: prefix)
            case .globalCondition(let prefix):
                return CQLCompletionProvider.matching(CQLCompletionProvider.globalFunctions, prefix: prefix)
            case .comparisonOperator(let prefix):
                return CQLCompletionProvider.matching(
                    CQLCompletionProvider.comparisonOperators, prefix: prefix)
            case .attributeName(let prefix):
                return CQLCompletionProvider.matching(CQLCompletionProvider.restrictionWords, prefix: prefix)
            case .value, .nodeAttribute, .regionName, .regionAttribute, .attributeValue, .featureName:
                // Attribute and region names come from a corpus; without one there is nothing to offer.
                return nil
            }
        }

        /// Shows the completion popup if the caret is somewhere with
        /// something to offer.
        ///
        /// `NSTextView.complete(_:)` is an action method - AppKit binds it
        /// to Escape/F5 and otherwise never calls it, so before this the
        /// feature was effectively invisible: in the New Concordance and
        /// Filter sheets Escape is the Cancel button's key equivalent, so
        /// it dismissed the sheet instead of completing. Driving it from
        /// the text-did-change hook makes it behave like a code editor,
        /// and Escape still works where it isn't taken.
        ///
        /// Only fires when there are candidates, so it can't flicker an
        /// empty popup, and never on deletion or while accepting a
        /// completion.
        func autoCompleteIfUseful() {
            guard lastEditWasInsertion, !isInsertingCompletion, !isAutoPairing, window?.firstResponder === self else { return }
            let range = rangeForUserCompletion
            guard range.location != NSNotFound else { return }
            guard let candidates = candidates(forPartialWordRange: range), !candidates.isEmpty else {
                return
            }
            isAutoTriggered = true
            defer { isAutoTriggered = false }
            complete(nil)
        }

        override func insertCompletion(
            _ word: String, forPartialWordRange charRange: NSRange, movement: Int, isFinal flag: Bool
        ) {
            isInsertingCompletion = true
            defer { isInsertingCompletion = false }
            super.insertCompletion(
                word, forPartialWordRange: charRange, movement: movement, isFinal: flag)
        }

        /// Auto-closes brackets and quotes, and steps over a closer that's
        /// already there instead of doubling it - see `CQLAutoPairing`.
        ///
        /// Routed through `insertText(_:replacementRange:)` rather than
        /// `keyDown`, so it applies to whatever produces the character
        /// (including a dead-key sequence or the character palette) and so
        /// it composes with `NSTextView`'s own undo grouping.
        override func insertText(_ string: Any, replacementRange: NSRange) {
            lastEditWasInsertion = true
            let input = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
            guard closesBrackets() else {
                super.insertText(string, replacementRange: replacementRange)
                return
            }
            switch CQLAutoPairing.action(
                forTyping: input, text: self.string, selectedRange: selectedRange()) {
            case .insert(let text, let caretOffset) where selectedRange().length == 0 && text.count == 2:
                // A new pair: the opener as typed, then the closer as a step of its own, so ⌘Z takes back only it.
                let start = selectedRange().location
                isAutoPairing = true
                super.insertText(String(text.prefix(1)), replacementRange: replacementRange)
                breakUndoCoalescing()
                // A keystroke's changes share the undo group of its event: close it after the opener, so the closer
                // gets one of its own.
                if let undo = undoManager, undo.groupingLevel == 1 {
                    undo.endUndoGrouping()
                    undo.beginUndoGrouping()
                }
                super.insertText(String(text.suffix(1)), replacementRange: NSRange(location: NSNotFound, length: 0))
                breakUndoCoalescing()
                setSelectedRange(NSRange(location: start + caretOffset, length: 0))
                autoPairOpener = start
                isAutoPairing = false
                autoCompleteIfUseful()
            case .insert(let text, let caretOffset):
                let start = selectedRange().location
                isAutoPairing = true
                super.insertText(text, replacementRange: replacementRange)
                setSelectedRange(NSRange(location: start + caretOffset, length: 0))
                isAutoPairing = false
                autoCompleteIfUseful()
            case .moveOver:
                setSelectedRange(NSRange(location: selectedRange().location + 1, length: 0))
            case .passThrough:
                super.insertText(string, replacementRange: replacementRange)
            }
        }

        /// Backspacing out of a pair this field has just made (`[|]`) removes both halves - otherwise
        /// auto-pairing leaves litter behind every time someone changes their mind. An empty pair it didn't make
        /// (typed, or left over from editing) loses one character, like any text.
        override func deleteBackward(_ sender: Any?) {
            lastEditWasInsertion = false
            let caret = selectedRange().location
            guard closesBrackets(), autoPairOpener == caret - 1,
                  CQLAutoPairing.deletesEmptyPair(text: string, selectedRange: selectedRange()) else {
                super.deleteBackward(sender)
                return
            }
            autoPairOpener = nil
            let range = NSRange(location: caret - 1, length: 2)
            guard shouldChangeText(in: range, replacementString: "") else { return }
            replaceCharacters(in: range, with: "")
            didChangeText()
        }
    }
}

extension CQLQueryField: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        recolor()
        invalidateHeight()
        onChange?()
        // Last, so the popup is positioned against the already-relaid-out
        // text rather than the pre-edit layout.
        textView.autoCompleteIfUseful()
    }
}
