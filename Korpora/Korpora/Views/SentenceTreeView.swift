import AppKit
import KorporaEngine

/// A sentence's dependency tree in the Tree style (docs/trees.md, the PDT style of the UDPipe web service and Treex): the
/// root at the top, every word one row below its head, left to right in sentence order (`DependencyTreeLayout`). A node
/// is a dot with its word under it and the attributes chosen in Settings > Trees under the word (the relation by default); straight edges join each dot to its head's. The
/// matched words are bold in the match colour (or their node's), their dots too. Several sentences (a hit across a
/// boundary) stand side by side. A tree that is not valid is not drawn: its words stand in a line, with a line saying why.
///
/// The extended context window's Tree view. Its size is `intrinsicContentSize`; a scroll view around it scrolls.
///
/// In the window the sentence stands in a line above its tree (`showsSentence`, js-treex-view's sentence strip),
/// linked to it: hovering a word there or a node marks both; clicking a word picks its node (the inspector shows it)
/// and a ring grows from the node and fades, so the eye finds it. A copy for a file or for printing has no strip.
final class SentenceTreeView: NSView, NSViewToolTipOwner, TreeDrawing {
    var trees: [SentenceTree] = [] { didSet { rebuild() } }
    var language: String? { didSet { rebuild() } }
    var colourNodes = false { didSet { rebuild() } }
    /// The sentence above the tree, linked to it.
    var showsSentence = false { didSet { if showsSentence != oldValue { rebuild() } } }
    /// The word under the pointer, in the sentence or in the tree (`showsSentence` only).
    private(set) var hovered: TokenSelection? { didSet { if hovered != oldValue { needsDisplay = true } } }
    /// The ring growing from a node since a word was clicked in the sentence.
    private(set) var pulse: (selection: TokenSelection, start: Date)?
    private var pulseTimer: Timer?
    static let pulseDuration: TimeInterval = 1

    override var isFlipped: Bool { true }

    private var labelFont: NSFont {
        NSFont.systemFont(ofSize: max(AppSettings.shared.resultsFont.pointSize - 2, 9))
    }
    private static let margin: CGFloat = 10
    private static let sentenceGap: CGFloat = 40
    private static let dotRadius: CGFloat = 3.5
    /// Between the dot and the word under it.
    private static let dotGap: CGFloat = 3

    private struct Placed {
        var tree: SentenceTree
        var layout: DependencyTreeLayout
        var words: [NSAttributedString]
        /// Under each word, a line for each attribute chosen (`AppSettings.treeNodeLabels`).
        var labels: [[NSAttributedString]]
        var offset: CGFloat
        /// Where each word stands in the sentence above the tree, from the sentence's left.
        var stripX: [CGFloat]
        /// How far right the tree stands, under a sentence wider than it.
        var treeShift: CGFloat = 0
    }

    private var placed: [Placed] = []
    private var messageHeight: CGFloat = 0
    /// The sentence above the tree and the gap under it (none without `showsSentence`).
    private var stripHeight: CGFloat = 0
    private static let stripGap: CGFloat = 16
    /// The attributes under the words, in order, and a line's height.
    private var labelAttributes: [String] = []
    private var labelHeight: CGFloat = 12
    private var contentSize = NSSize.zero

    /// The words' tooltips, the view their owner (see `SentenceArcsView`: a string as the owner crashes).
    private(set) var toolTips: [(rect: NSRect, text: String, selection: TokenSelection)] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsDidChange),
                                               name: AppSettings.didChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// The labels or the colours may have changed.
    @objc private func settingsDidChange() {
        let size = intrinsicContentSize
        rebuild()
        if intrinsicContentSize != size, frame.size == size { setFrameSize(intrinsicContentSize) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        toolTips.first { $0.rect.contains(point) }?.text ?? ""
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: contentSize.width + 2 * Self.margin, height: contentSize.height + 2 * Self.margin)
    }

    private func rebuild() {
        let font = labelFont
        labelAttributes = AppSettings.shared.treeNodeLabels
        labelHeight = ceil(font.ascender - font.descender + font.leading)
        var x: CGFloat = 0
        var height: CGFloat = 0
        messageHeight = 0
        stripHeight = 0
        hovered = nil
        placed = trees.map { tree in
            let words = tree.tokens.map { token -> NSAttributedString in
                KWICCellView.styledText(token.form, bold: token.isMatch, color: colour(of: token), language: language)
            }
            // Coloured when drawn (`TreeColors`).
            let labels = tree.tokens.map { token in
                labelAttributes.map {
                    NSAttributedString(string: SentenceArcsView.value(of: $0, for: token), attributes: [.font: font])
                }
            }
            let widths = zip(words, labels).map { word, lines in
                Double(ceil(([word] + lines).map { $0.size().width }.max() ?? 0))
            }
            let heights = words.map { word in
                Double(2 * Self.dotRadius + Self.dotGap + ceil(word.size().height)
                       + CGFloat(labelAttributes.count) * labelHeight)
            }
            let depths = tree.depths ?? tree.tokens.map { _ in 0 }
            let layout = DependencyTreeLayout(widths: widths, heights: heights, depths: depths)
            var advance = CGFloat(layout.width)
            // The sentence's words a space apart, over the middle of the tree (or the tree under its middle).
            var stripX: [CGFloat] = []
            if showsSentence {
                let space = NSAttributedString(string: " ", attributes: [.font: AppSettings.shared.resultsFont]).size().width
                var position: CGFloat = 0
                // A space after each word, but where the corpus says `SpaceAfter=No` (as in its text).
                for (index, word) in words.enumerated() {
                    stripX.append(position)
                    let joined = (tree.tokens[index].attributes["misc"] ?? "").split(separator: "|").contains("SpaceAfter=No")
                    position += ceil(word.size().width) + (joined || index == words.count - 1 ? 0 : space)
                }
                let stripWidth = position
                let shift = (CGFloat(layout.width) - stripWidth) / 2
                stripX = stripX.map { $0 + max(shift, 0) }
                advance = max(advance, stripWidth)
                stripHeight = max(stripHeight, (words.map { ceil($0.size().height) }.max() ?? 0) + Self.stripGap)
            }
            if !tree.isValid {
                let message = invalidMessage(for: tree, font: font)
                advance = max(advance, ceil(message.size().width))
                messageHeight = max(messageHeight, ceil(message.size().height) + 8)
            }
            height = max(height, CGFloat(layout.height))
            defer { x += advance + Self.sentenceGap }
            return Placed(tree: tree, layout: layout, words: words, labels: labels, offset: x, stripX: stripX)
        }
        // A sentence wider than its tree: the tree under the sentence's middle.
        for index in placed.indices where !placed[index].stripX.isEmpty {
            let stripWidth = (placed[index].stripX.last ?? 0) + ceil(placed[index].words.last?.size().width ?? 0)
                - (placed[index].stripX.first ?? 0)
            placed[index].treeShift = max((stripWidth - CGFloat(placed[index].layout.width)) / 2, 0)
        }
        contentSize = NSSize(width: max(x - Self.sentenceGap, 0), height: height + messageHeight + stripHeight)
        invalidateIntrinsicContentSize()
        removeAllToolTips()
        toolTips = placed.enumerated().flatMap { sentence, item in
            item.tree.tokens.indices.flatMap { index in
                let tip = SentenceArcsView.toolTip(for: index, in: item.tree)
                let selection = TokenSelection(sentence: sentence, token: index)
                return [(nodeRect(item, index), tip, selection)]
                    + (item.stripX.isEmpty ? [] : [(stripRect(item, index), tip, selection)])
            }
        }
        for tip in toolTips { addToolTip(tip.rect, owner: self, userData: nil) }
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Dependency tree: " + trees.map { $0.tokens.map(\.form).joined(separator: " ") }.joined(separator: " "))
        needsDisplay = true
    }

    private func colour(of token: SentenceTree.Token) -> NSColor {
        if token.isMatch, colourNodes, let node = token.node { return NodeColors.color(at: node) }
        return token.isMatch ? AppSettings.shared.matchColor : .labelColor
    }

    private func invalidMessage(for tree: SentenceTree, font: NSFont) -> NSAttributedString {
        NSAttributedString(
            string: "This sentence\u{2019}s parse tree is invalid. " + (tree.problemDescription ?? ""),
            attributes: [.font: NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask),
                         .foregroundColor: NSColor.secondaryLabelColor])
    }

    private func nodeRect(_ item: Placed, _ index: Int) -> NSRect {
        NSRect(x: Self.margin + item.offset + item.treeShift + CGFloat(item.layout.x[index]),
               y: Self.margin + stripHeight + messageHeight + CGFloat(item.layout.y[index]),
               width: CGFloat(item.layout.widths[index]),
               height: 2 * Self.dotRadius + Self.dotGap + ceil(item.words[index].size().height)
                   + CGFloat(labelAttributes.count) * labelHeight)
    }

    /// A word's box in the sentence above the tree.
    private func stripRect(_ item: Placed, _ index: Int) -> NSRect {
        let size = item.words[index].size()
        return NSRect(x: Self.margin + item.offset + item.stripX[index], y: Self.margin,
                      width: ceil(size.width), height: ceil(size.height))
    }

    /// The word in the sentence above the tree at `point`, if any.
    func sentenceWord(at point: NSPoint) -> TokenSelection? {
        for (sentence, item) in placed.enumerated() where !item.stripX.isEmpty {
            if let index = item.words.indices.first(where: { stripRect(item, $0).insetBy(dx: -2, dy: -2).contains(point) }) {
                return TokenSelection(sentence: sentence, token: index)
            }
        }
        return nil
    }

    /// The node (its dot, word and labels) at `point`, if any.
    func node(at point: NSPoint) -> TokenSelection? {
        for (sentence, item) in placed.enumerated() {
            if let index = item.tree.tokens.indices.first(where: { nodeRect(item, $0).contains(point) }) {
                return TokenSelection(sentence: sentence, token: index)
            }
        }
        return nil
    }

    /// Where a word is in the sentence above the tree and in the tree (for tests and for scrolling to it).
    func rects(of selection: TokenSelection) -> (sentence: NSRect?, node: NSRect)? {
        guard placed.indices.contains(selection.sentence) else { return nil }
        let item = placed[selection.sentence]
        guard item.tree.tokens.indices.contains(selection.token) else { return nil }
        return (item.stripX.isEmpty ? nil : stripRect(item, selection.token), nodeRect(item, selection.token))
    }

    private func dotCentre(_ item: Placed, _ index: Int) -> NSPoint {
        let rect = nodeRect(item, index)
        return NSPoint(x: rect.midX, y: rect.minY + Self.dotRadius)
    }

    // MARK: Picking a word

    /// Whether a click picks a word (the extended context window's inspector); otherwise clicks go on, as to the
    /// concordance's row under the arcs strip.
    var allowsSelection = false
    /// The word picked, drawn highlighted.
    var selection: TokenSelection? { didSet { if selection != oldValue { needsDisplay = true } } }
    /// Told when a click or Escape changes `selection`.
    var onSelectionChange: ((TokenSelection?) -> Void)?

    override var acceptsFirstResponder: Bool { allowsSelection }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { allowsSelection }

    /// A node under the click picks it, or (picked already) lets it go; a click beside the words lets it go. A word in
    /// the sentence above picks its node and rings it.
    override func mouseDown(with event: NSEvent) {
        guard allowsSelection else { return super.mouseDown(with: event) }
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        if let word = sentenceWord(at: point) {
            pick(word)
            ring(word)
            return
        }
        let hit = node(at: point)
        pick(hit == selection ? nil : hit)
    }

    /// A ring grows from the node of `selection` and fades (`pulseDuration`); without motion, it only fades. The node
    /// is scrolled into view.
    func ring(_ selection: TokenSelection) {
        guard let rect = rects(of: selection)?.node else { return }
        scrollToVisible(rect.insetBy(dx: -30, dy: -30))
        pulse = (selection, Date())
        pulseTimer?.invalidate()
        pulseTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                self.needsDisplay = true
                if let pulse = self.pulse, Date().timeIntervalSince(pulse.start) > Self.pulseDuration {
                    self.pulse = nil
                    timer.invalidate()
                }
            }
        }
    }

    // MARK: Hovering

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas where area.owner === self { removeTrackingArea(area) }
        guard showsSentence else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow,
                                                              .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        guard showsSentence else { return super.mouseMoved(with: event) }
        hover(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
    }

    /// Marks the word at `point`, in the sentence or in the tree.
    func hover(at point: NSPoint) {
        hovered = sentenceWord(at: point) ?? node(at: point)
    }

    override func keyDown(with event: NSEvent) {
        if allowsSelection, event.keyCode == 53, selection != nil { pick(nil) } else { super.keyDown(with: event) }
    }

    func pick(_ new: TokenSelection?) {
        selection = new
        onSelectionChange?(new)
    }

    override func draw(_ dirtyRect: NSRect) {
        render(on: AppKitTreeCanvas())
    }

    /// The drawing, on the screen or into a file (`TreeDrawingExport`).
    func render(on canvas: TreeCanvas) {
        let font = labelFont
        let colours = TreeColors.current(avoiding: SentenceArcsView.hitColours(of: trees, colourNodes: colourNodes))
        let mark = NSColor.selectedContentBackgroundColor
        for (sentence, item) in placed.enumerated() {
            let tokens = item.tree.tokens
            // The sentence above, its word under the pointer or picked marked.
            for index in item.stripX.indices {
                let rect = stripRect(item, index)
                let selection = TokenSelection(sentence: sentence, token: index)
                if self.selection == selection {
                    SentenceArcsView.drawSelection(around: rect, on: canvas)
                } else if hovered == selection {
                    canvas.fill(NSBezierPath(roundedRect: rect.insetBy(dx: -3, dy: -2), xRadius: 4, yRadius: 4),
                                colour: mark.withAlphaComponent(0.15))
                }
                canvas.draw(SentenceArcsView.recoloured(item.words[index], isMatch: tokens[index].isMatch, colours: colours),
                            at: rect.origin)
            }
            if !item.tree.isValid {
                canvas.draw(invalidMessage(for: item.tree, font: font),
                            at: NSPoint(x: Self.margin + item.offset, y: Self.margin + stripHeight))
            }
            // Edges first, under the dots.
            for (index, token) in tokens.enumerated() {
                guard let head = token.head else { continue }
                let path = NSBezierPath()
                path.move(to: dotCentre(item, head))
                path.line(to: dotCentre(item, index))
                canvas.stroke(path, colour: token.isMatch && tokens[head].isMatch ? AppSettings.shared.matchColor : colours.edges,
                              width: 1.5)
            }
            for index in tokens.indices {
                let rect = nodeRect(item, index)
                let centre = dotCentre(item, index)
                let selection = TokenSelection(sentence: sentence, token: index)
                let dot = NSBezierPath(ovalIn: NSRect(x: centre.x - Self.dotRadius, y: centre.y - Self.dotRadius,
                                                      width: 2 * Self.dotRadius, height: 2 * Self.dotRadius))
                canvas.fill(dot, colour: tokens[index].isMatch ? colour(of: tokens[index]) : colours.nodes)
                canvas.stroke(dot, colour: .secondaryLabelColor, width: 1)
                let word = SentenceArcsView.recoloured(item.words[index], isMatch: tokens[index].isMatch, colours: colours)
                let wordY = rect.minY + 2 * Self.dotRadius + Self.dotGap
                // An edge leaving a dot runs down past the word under it: the label sits on a box, as in js-treex-view.
                canvas.fill(NSBezierPath(rect: NSRect(x: rect.minX - 1, y: wordY, width: rect.width + 2,
                                                      height: rect.maxY - wordY)),
                            colour: NSColor.textBackgroundColor.withAlphaComponent(0.9))
                if hovered == selection, self.selection != selection {
                    canvas.fill(NSBezierPath(roundedRect: rect.insetBy(dx: -3, dy: -2), xRadius: 4, yRadius: 4),
                                colour: mark.withAlphaComponent(0.15))
                }
                canvas.draw(word, at: NSPoint(x: rect.midX - word.size().width / 2, y: wordY))
                for (line, label) in item.labels[index].enumerated() {
                    let text = SentenceArcsView.coloured(label, attribute: labelAttributes[line], colours: colours)
                    canvas.draw(text, at: NSPoint(x: rect.midX - text.size().width / 2,
                                                  y: wordY + ceil(word.size().height) + CGFloat(line) * labelHeight))
                }
                if self.selection == selection {
                    SentenceArcsView.drawSelection(around: rect, on: canvas)
                }
            }
            // The ring from a node whose word was clicked in the sentence.
            if let pulse, pulse.selection.sentence == sentence, tokens.indices.contains(pulse.selection.token) {
                let progress = min(max(Date().timeIntervalSince(pulse.start) / Self.pulseDuration, 0), 1)
                let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                let radius = Self.dotRadius + 4 + (still ? 4 : 22 * CGFloat(progress))
                let centre = dotCentre(item, pulse.selection.token)
                canvas.stroke(NSBezierPath(ovalIn: NSRect(x: centre.x - radius, y: centre.y - radius,
                                                          width: 2 * radius, height: 2 * radius)),
                              colour: mark.withAlphaComponent(1 - CGFloat(progress)), width: 2)
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
