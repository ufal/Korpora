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
        window.contentMinSize = NSSize(width: 360, height: 150)
        window.title = source?.title("Extended Context") ?? "Extended Context"
        self.init(window: window)
        viewController.fitWindow()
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
    private(set) var textScroll: NSScrollView!
    let arcsView = SentenceArcsView()
    let treeView = SentenceTreeView()
    private var arcsScroll: NSScrollView!
    private var treeScroll: NSScrollView!
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private var sentenceStack: NSStackView?
    /// The source's lines at the top.
    private var header: NSView?
    /// The picked word's attributes, beside the arcs or the tree while a word is picked in them.
    let inspector = TokenInspectorView()
    private var drawingTrailing: [NSLayoutConstraint] = []
    private static let inspectorWidth: CGFloat = 250
    /// Between the window's edges and what is in it (the Human Interface Guidelines' 20 points).
    static let margin: CGFloat = 20
    /// Room around a drawing inside its frame, when the window fits it.
    static let drawingPadding: CGFloat = 12
    /// The widest a passage of text is set when the window fits it: about 80 characters, for reading.
    static let readingWidth: CGFloat = 640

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
        treeView.showsSentence = true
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

        header = headerStack
        let views: [NSView] = [headerStack, displayControl, sentenceStack, scrollView, arcsScroll, treeScroll, messageLabel, inspector]
        for v in views {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        headerStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        // The header's top line sets the height when the switch is the taller (no wrapping header).
        let underHeader = scrollView.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 10)
        underHeader.priority = .defaultHigh
        let margin = Self.margin
        var constraints = [
            headerStack.topAnchor.constraint(equalTo: root.topAnchor, constant: margin),
            headerStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: margin),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: sentenceStack.leadingAnchor, constant: -12),
            sentenceStack.centerYAnchor.constraint(equalTo: displayControl.centerYAnchor),
            sentenceStack.trailingAnchor.constraint(equalTo: displayControl.leadingAnchor, constant: -12),
            displayControl.topAnchor.constraint(equalTo: root.topAnchor, constant: margin - 2),
            displayControl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -margin),

            underHeader,
            scrollView.topAnchor.constraint(greaterThanOrEqualTo: displayControl.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: margin),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -margin),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -margin),

            messageLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
            messageLabel.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 16),
            messageLabel.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -16),
        ]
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
        fitWindow()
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
        let changed = inspector.isHidden == shown
        defer { if changed { fitWindow() } }
        inspector.isHidden = !shown
        for constraint in drawingTrailing { constraint.constant = shown ? -(Self.inspectorWidth + 10) : 0 }
    }

    // MARK: Fitting the window

    /// The size of the window's content that shows what it shows whole, with room around it (`margin` to the window's
    /// edges, `drawingPadding` around a drawing; a passage set at most `readingWidth` wide), and no bigger than the
    /// screen: the passage, the drawing and the inspector beside it, the header's line.
    func fittingContentSize(screen: NSRect? = nil) -> NSSize {
        view.layoutSubtreeIfNeeded()
        // What is not the frame of the content: the header, the gaps, the margins.
        let chromeHeight = view.bounds.height - textScroll.frame.height
        var body: NSSize
        switch display {
        case .text:
            body = Self.textSize(attributedText, maximumWidth: Self.readingWidth)
        case .arcs, .tree:
            let drawing = display == .arcs ? arcsView.intrinsicContentSize : treeView.intrinsicContentSize
            body = messageLabel.isHidden
                ? NSSize(width: drawing.width + 2 * Self.drawingPadding, height: drawing.height + 2 * Self.drawingPadding)
                : NSSize(width: 360, height: 120)
        }
        let frame = NSScrollView.frameSize(forContentSize: body, horizontalScrollerClass: nil, verticalScrollerClass: nil,
                                           borderType: .bezelBorder, controlSize: .regular, scrollerStyle: .overlay)
        var width = frame.width + 2 * Self.margin
        var height = chromeHeight + frame.height
        if !inspector.isHidden {
            width += Self.inspectorWidth + 10
            height = max(height, chromeHeight + 260)
        }
        // The header's line: the source on the left, the sentence steps and the switch on the right.
        var header = Self.margin + (self.header?.fittingSize.width ?? 0) + Self.margin
        if let sentenceStack, !sentenceStack.isHidden { header += sentenceStack.fittingSize.width + 12 }
        if !displayControl.isHidden { header += displayControl.fittingSize.width + 12 }
        width = max(width, header, 360)
        height = max(height, 150)
        if let screen {
            width = min(width, screen.width)
            height = min(height, screen.height)
        }
        return NSSize(width: ceil(width), height: ceil(height))
    }

    /// The text view's size for `text` set at most `maximumWidth` wide (with the text view's insets and padding).
    static func textSize(_ text: NSAttributedString, maximumWidth: CGFloat) -> NSSize {
        let inset: CGFloat = 8, padding: CGFloat = 5
        let natural = ceil(text.size().width) + 2 * (inset + padding) + 2
        let width = min(natural, maximumWidth)
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: width - 2 * inset, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = padding
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        return NSSize(width: width, height: ceil(layout.usedRect(for: container).height) + 2 * inset + 1)
    }

    /// Set once the user has resized the window by hand: from then on it keeps their size.
    private(set) var sizedByUser = false
    private var liveResizeObserver: NSObjectProtocol?
    /// While `fitWindow` resizes it: its animation is a live resize too, but not the user's.
    private var fitting = false

    /// Sizes the window to `fittingContentSize`, its top left corner where it is (kept on the screen): when it opens,
    /// and when what it shows changes (the text, the arcs, the tree, another sentence, the inspector). Not once the
    /// user has resized it (a live resize not of its own making): their size stays.
    func fitWindow() {
        guard let window = view.window else { return }
        if liveResizeObserver == nil {
            liveResizeObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didEndLiveResizeNotification, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.fitting == false { self?.sizedByUser = true } }
            }
        }
        guard !sizedByUser else { return }
        let screen = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let room = screen.map { window.contentRect(forFrameRect: $0).size }
        let size = fittingContentSize(screen: room.map { NSRect(origin: .zero, size: $0) })
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        if let screen {
            frame.origin.x = max(screen.minX, min(frame.minX, screen.maxX - frame.width))
            frame.origin.y = max(screen.minY, min(frame.minY, screen.maxY - frame.height))
        }
        guard frame != window.frame else { return }
        fitting = true
        window.setFrame(frame, display: true, animate: window.isVisible)
        fitting = false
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
        fitWindow()
        for scroll in [arcsScroll, treeScroll] where scroll?.isHidden == false {
            (scroll?.contentView as? AnchoredClipView)?.scrollToAnchor()
        }
    }

    /// File > Print… (see `WindowPrinting`): the passage, or the arcs or the tree when they are showing.
    @objc func printWindowContents(_ sender: Any?) {
        // The arcs or the tree: a copy of the drawing, the whole of it, in the light appearance.
        if let drawing = drawingCopy() {
            drawing.appearance = NSAppearance(named: .aqua)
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

    /// A copy of the drawing showing (the arcs or the tree of the sentence showing), the whole of it, with nothing
    /// picked, hovered or linked: for printing and for a file. Nil while the text shows or there is no tree.
    func drawingCopy() -> (any TreeDrawing)? {
        guard display != .text, let shown = shownTree else { return nil }
        let drawing: any TreeDrawing
        if display == .arcs {
            let arcs = SentenceArcsView()
            arcs.language = language
            arcs.colourNodes = colourNodes
            arcs.trees = [shown]
            drawing = arcs
        } else {
            let tree = SentenceTreeView()
            tree.language = language
            tree.colourNodes = colourNodes
            tree.trees = [shown]
            drawing = tree
        }
        drawing.setFrameSize(drawing.intrinsicContentSize)
        return drawing
    }

    /// File > Export… (`ResultsExporting`). The text: the passage as plain text, RTF or Word, the match and its nodes
    /// in their colours (not in plain text), after where it comes from; RTF and Word also carry that in their own
    /// properties. The arcs or the tree: the sentence showing as PDF, PNG or SVG (docs/trees.md, step 4), in the light
    /// appearance. In a corpus with dependencies, CoNLL-U from either: the hit's sentences, where they come from as
    /// comments.
    @objc func exportResults(_ sender: Any?) {
        let window = view.window
        let lines = sourceLines
        let text = attributedText
        let title = origin?.title("Extended Context") ?? "Extended Context"
        let drawing = drawingCopy()
        let formats = drawing != nil ? ExportFormatOption.drawing
            : ExportFormatOption.text + (loadTrees != nil ? [.conllu] : [])
        let trees = self.trees
        let loadTrees = self.loadTrees
        ExportPanel.run(in: window, suggestedName: "Extended Context", formats: formats,
                        formatDefaultsKey: drawing != nil ? "ExportDrawingFormat" : "ExportTextFormat") { choice in
            let source = choice.includeSource ? lines : []
            do {
                if choice.format == .conllu {
                    Task { @MainActor in
                        do {
                            var read = trees ?? []
                            if trees == nil, let loadTrees { read = try await loadTrees() }
                            let comments = source.map { "\($0.label.lowercased()) = \($0.value)" }
                            try Data(SentenceTree.conllu(read, comments: comments).utf8).write(to: choice.url, options: .atomic)
                            ExportMetadata.write(lines, to: choice.url)
                        } catch {
                            ExportPanel.showError(error, in: window)
                        }
                    }
                    return
                }
                if let drawing {
                    let data: Data?
                    switch choice.format {
                    case .pdf: data = TreeDrawingExport.pdf(drawing)
                    case .png: data = TreeDrawingExport.png(drawing)
                    default:
                        data = Data(TreeDrawingExport.svg(drawing, title: title, description: source.map(\.text)).utf8)
                    }
                    guard let data else { throw CocoaError(.fileWriteUnknown) }
                    try data.write(to: choice.url, options: .atomic)
                    ExportMetadata.write(lines, to: choice.url)
                    return
                }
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
