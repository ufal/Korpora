import Cocoa
import KorporaEngine

/// KonText's own "concordance detail" view (Phase 6.6): much wider context
/// than the table row shows, for one specific hit, with the match itself
/// bolded/accent-colored so it stays easy to find in a long passage.
///
/// A plain non-modal window (`show(_:)` on `ConcordanceViewController`'s
/// existing disposable-auxiliary-window pattern - same as Collocations/
/// Frequency), not a sheet - a sheet can only ever have one open per
/// parent window, which can't support "more than one Extended Context
/// visible at once" (`AppSettings.allowMultipleExtendedContexts`). Shows
/// which hit it's for (corpus/document/sentence - see
/// `ConcordanceDocument.ExtendedContextInfo`) since, once several of
/// these can be open side by side, nothing else on screen says which
/// window belongs to which line.
final class ExtendedContextWindowController: NSWindowController {
    /// `trees`: the hit's sentence trees, for a corpus with dependencies (nil: the window has only the passage).
    convenience init(info: ConcordanceDocument.ExtendedContextInfo, before: String, match: String, after: String,
                     matchNodes: [Int?] = [], source: AnalysisSource? = nil, language: String? = nil,
                     trees: (() async throws -> [SentenceTree])? = nil, colourNodes: Bool = false) {
        let viewController = ExtendedContextDetailViewController(
            info: info, before: before, match: match, after: after, matchNodes: matchNodes, source: source,
            language: language, trees: trees, colourNodes: colourNodes)
        let window = NSWindow(contentViewController: viewController)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: trees == nil ? 520 : 640, height: 360))
        window.contentMinSize = NSSize(width: 360, height: 200)
        window.title = source?.title("Extended Context") ?? "Extended Context"
        self.init(window: window)
        source?.onNameChange { [weak window] in window?.title = source?.title("Extended Context") ?? "Extended Context" }
    }
}

/// What the extended context window shows (its header's switch, for that window alone).
enum ExtendedContextDisplay: Int {
    case text, arcs, tree
}

final class ExtendedContextDetailViewController: NSViewController, ResultsExporting {
    private let info: ConcordanceDocument.ExtendedContextInfo
    let attributedText: NSAttributedString
    /// Where the hit comes from (nil: from no concordance, as in tests).
    private let origin: AnalysisSource?
    private let language: String?
    private let loadTrees: (() async throws -> [SentenceTree])?
    private let colourNodes: Bool
    /// The hit's trees once read (the first switch to Arcs or Tree reads them).
    private(set) var trees: [SentenceTree]?
    /// The sentence the drawings show, of a hit across a sentence boundary: at first the one its first matched word is in.
    private(set) var sentenceIndex = 0
    /// The sentence the drawings show.
    var shownTree: SentenceTree? { trees.flatMap { $0.indices.contains(sentenceIndex) ? $0[sentenceIndex] : nil } }
    /// "Sentence 1 of 2" and its steps, for a hit across a sentence boundary.
    let sentenceLabel = NSTextField(labelWithString: "")
    let sentenceStepper = NSSegmentedControl(
        images: [NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Previous sentence")!,
                 NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Next sentence")!],
        trackingMode: .momentary, target: nil, action: nil)

    /// Text | Arcs | Tree, in a corpus with dependencies.
    let displayControl = NSSegmentedControl(labels: ["Text", "Arcs", "Tree"], trackingMode: .selectOne,
                                            target: nil, action: nil)
    private(set) var display = ExtendedContextDisplay.text
    private var textScroll: NSScrollView!
    let arcsView = SentenceArcsView()
    let treeView = SentenceTreeView()
    private var arcsScroll: NSScrollView!
    private var treeScroll: NSScrollView!
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private var sentenceStack: NSStackView?
    /// The picked word's attributes, beside the arcs or the tree while a word is picked in them.
    let inspector = TokenInspectorView()
    private var drawingTrailing: [NSLayoutConstraint] = []
    private static let inspectorWidth: CGFloat = 250

    init(info: ConcordanceDocument.ExtendedContextInfo, before: String, match: String, after: String,
         matchNodes: [Int?], source: AnalysisSource?, language: String? = nil,
         trees: (() async throws -> [SentenceTree])? = nil, colourNodes: Bool = false) {
        origin = source
        self.info = info
        self.language = language
        loadTrees = trees
        self.colourNodes = colourNodes
        attributedText = Self.makeAttributedString(
            before: before, match: match, after: after, matchNodes: matchNodes, language: language)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        // No `preferredContentSize`: on a window's content view controller it fixes the window's size.
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 340))

        let headerStack: NSView
        if let origin {
            headerStack = AnalysisSourceHeaderView(source: origin, details: info.detailLines)
        } else {
            let stack = NSStackView()
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 2
            for line in info.headerLines {
                let label = NSTextField(labelWithString: line)
                label.font = .systemFont(ofSize: 11)
                label.textColor = .secondaryLabelColor
                stack.addArrangedSubview(label)
            }
            headerStack = stack
        }

        // `.scrollableTextView()` - not a hand-assembled NSScrollView +
        // NSTextView pair - already wires up wrapping/resizing correctly
        // for a plain "scrollable block of text" use like this one.
        let scrollView = NSTextView.scrollableTextView()
        let textView = scrollView.documentView as! NSTextView
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.textStorage?.setAttributedString(attributedText)
        scrollView.borderType = .bezelBorder
        textScroll = scrollView
        arcsScroll = Self.drawingScrollView(arcsView)
        treeScroll = Self.drawingScrollView(treeView)
        arcsScroll.isHidden = true
        treeScroll.isHidden = true
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center
        messageLabel.isHidden = true

        displayControl.segmentStyle = .rounded
        displayControl.controlSize = .small
        displayControl.selectedSegment = 0
        displayControl.target = self
        displayControl.action = #selector(displayChanged(_:))
        displayControl.setToolTip("The passage around the hit", forSegment: 0)
        displayControl.setToolTip("The dependency arcs of the hit\u{2019}s sentence", forSegment: 1)
        displayControl.setToolTip("The dependency tree of the hit\u{2019}s sentence", forSegment: 2)
        displayControl.isHidden = loadTrees == nil

        inspector.isHidden = true
        arcsView.allowsSelection = true
        treeView.allowsSelection = true
        arcsView.onSelectionChange = { [weak self] in self?.select($0) }
        treeView.onSelectionChange = { [weak self] in self?.select($0) }

        sentenceLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        sentenceLabel.textColor = .secondaryLabelColor
        sentenceStepper.segmentStyle = .rounded
        sentenceStepper.controlSize = .small
        sentenceStepper.target = self
        sentenceStepper.action = #selector(stepSentence(_:))
        sentenceStepper.setToolTip("The previous sentence of the hit", forSegment: 0)
        sentenceStepper.setToolTip("The next sentence of the hit", forSegment: 1)
        let sentenceStack = NSStackView(views: [sentenceLabel, sentenceStepper])
        sentenceStack.spacing = 6
        self.sentenceStack = sentenceStack
        sentenceStack.isHidden = true

        let views: [NSView] = [headerStack, displayControl, sentenceStack, scrollView, arcsScroll, treeScroll, messageLabel, inspector]
        for v in views {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        headerStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        var constraints = [
            headerStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            headerStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: sentenceStack.leadingAnchor, constant: -12),
            sentenceStack.centerYAnchor.constraint(equalTo: displayControl.centerYAnchor),
            sentenceStack.trailingAnchor.constraint(equalTo: displayControl.leadingAnchor, constant: -12),
            displayControl.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            displayControl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            scrollView.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 10),
            scrollView.topAnchor.constraint(greaterThanOrEqualTo: displayControl.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),

            messageLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            messageLabel.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
        ]
        // The header's top line sets the height when the switch is the taller (no wrapping header).
        constraints[5].priority = .defaultHigh
        for drawing in [arcsScroll!, treeScroll!] {
            let trailing = drawing.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor)
            drawingTrailing.append(trailing)
            constraints += [
                drawing.topAnchor.constraint(equalTo: scrollView.topAnchor),
                drawing.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
                trailing,
                drawing.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            ]
        }
        constraints += [
            inspector.topAnchor.constraint(equalTo: scrollView.topAnchor),
            inspector.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            inspector.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            inspector.widthAnchor.constraint(equalToConstant: Self.inspectorWidth),
        ]
        NSLayoutConstraint.activate(constraints)

        view = root
    }

    /// Draws sentence `index` of the hit (one at a time: a hit across a boundary steps through them), nothing picked.
    func showSentence(_ index: Int) {
        guard let trees, trees.indices.contains(index) else { return }
        sentenceIndex = index
        arcsView.trees = [trees[index]]
        arcsView.setFrameSize(arcsView.intrinsicContentSize)
        treeView.trees = [trees[index]]
        treeView.setFrameSize(treeView.intrinsicContentSize)
        select(nil)
        sentenceLabel.stringValue = "Sentence \(index + 1) of \(trees.count)"
        sentenceStepper.setEnabled(index > 0, forSegment: 0)
        sentenceStepper.setEnabled(index < trees.count - 1, forSegment: 1)
        for scroll in [arcsScroll, treeScroll] { (scroll?.contentView as? AnchoredClipView)?.scrollToAnchor() }
    }

    @objc private func stepSentence(_ sender: NSSegmentedControl) {
        showSentence(sentenceIndex + (sender.selectedSegment == 0 ? -1 : 1))
    }

    /// A word picked in the arcs or the tree: picked in both, its attributes beside the drawing; nil lets it go.
    func select(_ selection: TokenSelection?) {
        arcsView.selection = selection
        treeView.selection = selection
        if let selection, let tree = shownTree, tree.tokens.indices.contains(selection.token) {
            inspector.show(tree, token: selection.token)
        }
        updateInspector()
    }

    /// The inspector shows beside a drawing while a word is picked; the drawing gives it room.
    private func updateInspector() {
        let shown = display != .text && arcsView.selection != nil
        inspector.isHidden = !shown
        for constraint in drawingTrailing { constraint.constant = shown ? -(Self.inspectorWidth + 10) : 0 }
    }

    /// A drawing in a scroll view both ways, centred while it is narrower than the window.
    private static func drawingScrollView(_ drawing: NSView) -> NSScrollView {
        let scroll = NSScrollView()
        let clip = AnchoredClipView()
        scroll.contentView = clip
        scroll.documentView = drawing
        scroll.hasHorizontalScroller = true
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        // As the passage's text view.
        scroll.drawsBackground = true
        scroll.backgroundColor = .textBackgroundColor
        clip.drawsBackground = true
        clip.backgroundColor = .textBackgroundColor
        return scroll
    }

    @objc private func displayChanged(_ sender: NSSegmentedControl) {
        let chosen = ExtendedContextDisplay(rawValue: sender.selectedSegment) ?? .text
        Task { await show(chosen) }
    }

    /// Shows the passage, the arcs or the tree; the first of the two drawings reads the hit's trees.
    func show(_ chosen: ExtendedContextDisplay) async {
        display = chosen
        displayControl.selectedSegment = chosen.rawValue
        if chosen != .text, trees == nil, let loadTrees {
            do {
                let read = try await loadTrees()
                trees = read
                arcsView.language = language
                arcsView.colourNodes = colourNodes
                treeView.language = language
                treeView.colourNodes = colourNodes
                showSentence(read.firstIndex { $0.tokens.contains(where: \.isMatch) } ?? 0)
                messageLabel.stringValue = read.isEmpty ? "This hit has no dependency tree." : ""
            } catch {
                messageLabel.stringValue = "The sentence\u{2019}s tree could not be read: \(error.localizedDescription)"
            }
        }
        guard display == chosen else { return }
        textScroll.isHidden = chosen != .text
        arcsScroll.isHidden = chosen != .arcs
        treeScroll.isHidden = chosen != .tree
        messageLabel.isHidden = chosen == .text || messageLabel.stringValue.isEmpty
        sentenceStack?.isHidden = chosen == .text || (trees?.count ?? 0) < 2
        updateInspector()
        for scroll in [arcsScroll, treeScroll] where scroll?.isHidden == false {
            (scroll?.contentView as? AnchoredClipView)?.scrollToAnchor()
        }
    }

    /// File > Print… (see `WindowPrinting`): the passage, or the arcs or the tree when they are showing.
    @objc func printWindowContents(_ sender: Any?) {
        // The arcs or the tree: a copy of the drawing, the whole of it.
        if display != .text, let shown = shownTree {
            let trees = [shown]
            let drawing: NSView
            if display == .arcs {
                let arcs = SentenceArcsView()
                arcs.language = language
                arcs.colourNodes = colourNodes
                arcs.trees = trees
                drawing = arcs
            } else {
                let tree = SentenceTreeView()
                tree.language = language
                tree.colourNodes = colourNodes
                tree.trees = trees
                drawing = tree
            }
            drawing.setFrameSize(drawing.intrinsicContentSize)
            WindowPrinting.run(drawing, jobTitle: view.window?.title ?? "Extended Context", in: view.window)
            return
        }
        // A copy laid out for the page: the window's own text view is as wide
        // as the window, and can't carry a page header.
        let page = PrintableTextView.laidOut(attributedText, width: 468)
        let header = origin?.printHeader("Extended Context", details: info.detailLines)
            ?? PrintHeader.attributed(info.headerLines)
        WindowPrinting.run(page, jobTitle: view.window?.title ?? "Extended Context", header: header, in: view.window)
    }

    /// Where the passage comes from, for an export.
    var sourceLines: [AnalysisSource.Line] {
        origin?.allLines(info.detailLines) ?? [.init(label: "Corpus", value: info.corpusName)] + info.detailLines
    }

    /// File > Export… (`ResultsExporting`): the passage as plain text, RTF or Word, the match and its nodes in their
    /// colours (not in plain text), after where it comes from; RTF and Word also carry that in their own properties.
    @objc func exportResults(_ sender: Any?) {
        let window = view.window
        let lines = sourceLines
        let text = attributedText
        let title = origin?.title("Extended Context") ?? "Extended Context"
        ExportPanel.run(in: window, suggestedName: "Extended Context", formats: ExportFormatOption.text,
                        formatDefaultsKey: "ExportTextFormat") { choice in
            do {
                let data = try PassageExporter.data(text, format: choice.format, title: title,
                                                    source: choice.includeSource ? lines : [], metadata: lines)
                try data.write(to: choice.url, options: .atomic)
                ExportMetadata.write(lines, to: choice.url)
            } catch {
                ExportPanel.showError(error, in: window)
            }
        }
    }

    private static func makeAttributedString(
        before: String, match: String, after: String, matchNodes: [Int?], language: String?
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        if !before.isEmpty {
            result.append(KWICCellView.styledText(before, bold: false, color: .labelColor, language: language))
            result.append(NSAttributedString(string: " ", attributes: [.font: AppSettings.shared.resultsFont]))
        }
        result.append(KWICCellView.styledMatch(match, nodes: matchNodes, language: language))
        if !after.isEmpty {
            result.append(NSAttributedString(string: " ", attributes: [.font: AppSettings.shared.resultsFont]))
            result.append(KWICCellView.styledText(after, bold: false, color: .labelColor, language: language))
        }
        return result
    }
}
