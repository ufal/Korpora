import AppKit
import KorporaEngine

/// A sentence's dependency tree in the Tree style (docs/trees.md, the PDT style of the UDPipe web service and Treex): the
/// root at the top, every word one row below its head, left to right in sentence order (`DependencyTreeLayout`). A node
/// is a dot with its word under it and the attributes chosen in Settings > Trees under the word (the relation by default); straight edges join each dot to its head's. The
/// matched words are bold in the match colour (or their node's), their dots too. Several sentences (a hit across a
/// boundary) stand side by side. A tree that is not valid is not drawn: its words stand in a line, with a line saying why.
///
/// The extended context window's Tree view. Its size is `intrinsicContentSize`; a scroll view around it scrolls.
final class SentenceTreeView: NSView, NSViewToolTipOwner {
    var trees: [SentenceTree] = [] { didSet { rebuild() } }
    var language: String? { didSet { rebuild() } }
    var colourNodes = false { didSet { rebuild() } }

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
    }

    private var placed: [Placed] = []
    private var messageHeight: CGFloat = 0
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
            if !tree.isValid {
                let message = invalidMessage(for: tree, font: font)
                advance = max(advance, ceil(message.size().width))
                messageHeight = max(messageHeight, ceil(message.size().height) + 8)
            }
            height = max(height, CGFloat(layout.height))
            defer { x += advance + Self.sentenceGap }
            return Placed(tree: tree, layout: layout, words: words, labels: labels, offset: x)
        }
        contentSize = NSSize(width: max(x - Self.sentenceGap, 0), height: height + messageHeight)
        invalidateIntrinsicContentSize()
        removeAllToolTips()
        toolTips = placed.enumerated().flatMap { sentence, item in
            item.tree.tokens.indices.map {
                (nodeRect(item, $0), SentenceArcsView.toolTip(for: $0, in: item.tree), TokenSelection(sentence: sentence, token: $0))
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
        NSRect(x: Self.margin + item.offset + CGFloat(item.layout.x[index]),
               y: Self.margin + messageHeight + CGFloat(item.layout.y[index]),
               width: CGFloat(item.layout.widths[index]),
               height: 2 * Self.dotRadius + Self.dotGap + ceil(item.words[index].size().height)
                   + CGFloat(labelAttributes.count) * labelHeight)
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

    /// A word under the click picks it, or (picked already) lets it go; a click beside the words lets it go.
    override func mouseDown(with event: NSEvent) {
        guard allowsSelection else { return super.mouseDown(with: event) }
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        let hit = toolTips.first { $0.rect.contains(point) }?.selection
        pick(hit == selection ? nil : hit)
    }

    override func keyDown(with event: NSEvent) {
        if allowsSelection, event.keyCode == 53, selection != nil { pick(nil) } else { super.keyDown(with: event) }
    }

    func pick(_ new: TokenSelection?) {
        selection = new
        onSelectionChange?(new)
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = labelFont
        let colours = TreeColors.current(avoiding: SentenceArcsView.hitColours(of: trees, colourNodes: colourNodes))
        for (sentence, item) in placed.enumerated() {
            let tokens = item.tree.tokens
            if !item.tree.isValid {
                invalidMessage(for: item.tree, font: font).draw(at: NSPoint(x: Self.margin + item.offset, y: Self.margin))
            }
            // Edges first, under the dots.
            for (index, token) in tokens.enumerated() {
                guard let head = token.head else { continue }
                let path = NSBezierPath()
                path.move(to: dotCentre(item, head))
                path.line(to: dotCentre(item, index))
                path.lineWidth = 1.5
                (token.isMatch && tokens[head].isMatch ? AppSettings.shared.matchColor : colours.edges).setStroke()
                path.stroke()
            }
            for index in tokens.indices {
                let rect = nodeRect(item, index)
                let centre = dotCentre(item, index)
                let dot = NSBezierPath(ovalIn: NSRect(x: centre.x - Self.dotRadius, y: centre.y - Self.dotRadius,
                                                      width: 2 * Self.dotRadius, height: 2 * Self.dotRadius))
                (tokens[index].isMatch ? colour(of: tokens[index]) : colours.nodes).setFill()
                dot.fill()
                NSColor.secondaryLabelColor.setStroke()
                dot.lineWidth = 1
                dot.stroke()
                let word = SentenceArcsView.recoloured(item.words[index], isMatch: tokens[index].isMatch, colours: colours)
                let wordY = rect.minY + 2 * Self.dotRadius + Self.dotGap
                // An edge leaving a dot runs down past the word under it: the label sits on a box, as in js-treex-view.
                NSColor.textBackgroundColor.withAlphaComponent(0.9).setFill()
                NSRect(x: rect.minX - 1, y: wordY, width: rect.width + 2, height: rect.maxY - wordY).fill()
                word.draw(at: NSPoint(x: rect.midX - word.size().width / 2, y: wordY))
                for (line, label) in item.labels[index].enumerated() {
                    let text = SentenceArcsView.coloured(label, attribute: labelAttributes[line], colours: colours)
                    text.draw(at: NSPoint(x: rect.midX - text.size().width / 2,
                                          y: wordY + ceil(word.size().height) + CGFloat(line) * labelHeight))
                }
                if selection == TokenSelection(sentence: sentence, token: index) {
                    SentenceArcsView.drawSelection(around: rect)
                }
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
