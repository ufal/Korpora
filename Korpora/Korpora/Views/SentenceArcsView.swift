import AppKit
import KorporaEngine

/// A sentence's dependency arcs (docs/trees.md, the arcs style): the words in one line in sentence order, the attributes
/// chosen in Settings > Trees under each word (`upos` by default), an arc above the line from each head to its dependent
/// with the relation on it, and an arrow from above to the root. Positions come from `DependencyArcsLayout`; this view
/// only measures and draws, in the style chosen (`ArcStyle`) and the tree colours (`TreeColors`). Several sentences (a
/// hit across a boundary) stand one after another. A tree that is not valid is not drawn: its words are, with a line
/// saying why (`SentenceTree.problemDescription`).
///
/// Used under an expanded concordance line (`ConcordanceViewController`) and in the extended context window. Its size is
/// `intrinsicContentSize`: as wide as the sentence needs (a scroll view around it scrolls a long one sideways).
final class SentenceArcsView: NSView, NSViewToolTipOwner, TreeDrawing {
    var trees: [SentenceTree] = [] { didSet { rebuild() } }
    /// The corpus's language, for the fonts of the words (as in the concordance).
    var language: String? { didSet { rebuild() } }
    /// Whether matched words are drawn in their query nodes' colours (two or more nodes, setting on).
    var colourNodes = false { didSet { rebuild() } }

    override var isFlipped: Bool { true }

    // Metrics, from the results font.
    private var labelFont: NSFont {
        NSFont.systemFont(ofSize: max(AppSettings.shared.resultsFont.pointSize - 3, 9))
    }
    private static let margin: CGFloat = 6
    private static let sentenceGap: CGFloat = 36
    private var style: ArcStyle { AppSettings.shared.arcStyle }
    /// The square and slanted styles' corners (Settings > Trees).
    private var cornerRadius: CGFloat { CGFloat(AppSettings.shared.arcCornerRadius) }

    private struct Placed {
        var tree: SentenceTree
        var layout: DependencyArcsLayout
        var words: [NSAttributedString]
        /// Under each word, a line for each attribute chosen (empty where the word has no value).
        var labels: [[NSAttributedString]]
        var offset: CGFloat
        /// The height of each of `layout.arcs` above the line, to its top.
        var arcHeights: [CGFloat]
        /// Where the root's arrow starts, above every arc.
        var rootHeight: CGFloat
    }

    private var placed: [Placed] = []
    /// The attributes under the words, in order (`AppSettings.arcWordLabels`).
    private var labelAttributes: [String] = []
    private var levelHeight: CGFloat = 16
    private var labelHeight: CGFloat = 12
    private var arcsHeight: CGFloat = 0
    private var wordHeight: CGFloat = 0
    private var contentWidth: CGFloat = 0
    private var labelsHeight: CGFloat { CGFloat(labelAttributes.count) * labelHeight }

    override init(frame: NSRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsDidChange),
                                               name: AppSettings.didChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// The style, the labels or the colours may have changed.
    @objc private func settingsDidChange() {
        let size = intrinsicContentSize
        rebuild()
        if intrinsicContentSize != size, frame.size == size { setFrameSize(intrinsicContentSize) }
    }

    /// Where the hit is along the view: the middle of its matched words (of the first sentence that has any), or the
    /// middle of the view without one. A sentence wider than the concordance line starts scrolled to put it under the
    /// match.
    var matchCentreX: CGFloat {
        for item in placed {
            let matched = item.tree.tokens.indices.filter { item.tree.tokens[$0].isMatch }
            guard let first = matched.first, let last = matched.last else { continue }
            return (wordRect(item, first).minX + wordRect(item, last).maxX) / 2
        }
        return intrinsicContentSize.width / 2
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: contentWidth + 2 * Self.margin,
               height: Self.margin + arcsHeight + wordHeight + labelsHeight + Self.margin)
    }

    /// The height for `trees` without making a view (the concordance sizes its row with it).
    static func height(for trees: [SentenceTree], language: String?) -> CGFloat {
        let view = SentenceArcsView()
        view.language = language
        view.trees = trees
        return view.intrinsicContentSize.height
    }

    /// The value of `attribute` for a token: `deprel` is its relation.
    static func value(of attribute: String, for token: SentenceTree.Token) -> String {
        attribute == "deprel" ? token.relation : token.attributes[attribute] ?? ""
    }

    private func rebuild() {
        let font = labelFont
        labelHeight = ceil(font.ascender - font.descender + font.leading)
        levelHeight = labelHeight + 4
        labelAttributes = AppSettings.shared.arcWordLabels
        var highest: CGFloat = 0
        var anyInvalid = false
        var x: CGFloat = 0
        placed = trees.map { tree in
            let words = tree.tokens.map { token -> NSAttributedString in
                KWICCellView.styledText(token.form, bold: token.isMatch,
                                        color: Self.colour(of: token, colourNodes: colourNodes), language: language)
            }
            // Coloured when drawn (`TreeColors`).
            let labels = tree.tokens.map { token in
                labelAttributes.map { NSAttributedString(string: Self.value(of: $0, for: token), attributes: [.font: font]) }
            }
            let widths = zip(words, labels).map { word, lines in
                Double(ceil(([word] + lines).map { $0.size().width }.max() ?? 0))
            }
            let heads = tree.tokens.map(\.head)
            let layout = makeLayout(widths: widths, heads: tree.isValid ? heads : heads.map { _ in nil },
                                    labels: tree.tokens.map(\.relation), font: font)
            var advance = CGFloat(layout.width)
            let arcHeights = self.arcHeights(of: layout, tree: tree, font: font)
            // One level more for the root arrow and its label.
            let rootHeight = style == .round
                ? (arcHeights.max() ?? 0) + levelHeight
                : height(ofLevel: layout.maxLevel + 1)
            if tree.isValid {
                highest = max(highest, rootHeight)
            } else {
                anyInvalid = true
                advance = max(advance, ceil(invalidMessage(for: tree, font: font).size().width))
            }
            defer { x += advance + Self.sentenceGap }
            return Placed(tree: tree, layout: layout, words: words, labels: labels, offset: x, arcHeights: arcHeights,
                          rootHeight: rootHeight)
        }
        contentWidth = max(x - Self.sentenceGap, 0)
        // Room for the root's label above its arrow; a message line where a tree can't be drawn.
        arcsHeight = trees.isEmpty ? 0 : ceil(highest + levelHeight / 2 + 4)
        if anyInvalid { arcsHeight = max(arcsHeight, labelHeight + 12) }
        wordHeight = placed.flatMap(\.words).map { ceil($0.size().height) }.max() ?? 0
        invalidateIntrinsicContentSize()
        rebuildToolTips()
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Dependency tree: " + trees.map { $0.tokens.map(\.form).joined(separator: " ") }.joined(separator: " "))
        needsDisplay = true
    }

    static func colour(of token: SentenceTree.Token, colourNodes: Bool) -> NSColor {
        if token.isMatch, colourNodes, let node = token.node { return NodeColors.color(at: node) }
        return token.isMatch ? AppSettings.shared.matchColor : .labelColor
    }

    // MARK: The shape of an arc

    /// An arc's height above the line (to its flat top) at `level`.
    private func height(ofLevel level: Int) -> CGFloat { CGFloat(level) * levelHeight - levelHeight / 2 }

    /// How far the slanted style's sides lean in: a little more for a higher arc, but less steeply, so the arcs on a
    /// word fan out from it without crossing.
    private func slant(level: Int, span: CGFloat) -> CGFloat {
        min(4 + 2 * CGFloat(level), span / 4)
    }

    /// The radius of a square or slanted arc's corners: the setting, as far as the arc's height and length allow.
    private func cornerRadius(height: CGFloat, span: CGFloat) -> CGFloat {
        max(min(cornerRadius, height, span / 2 - 2), 0)
    }

    /// The room an arc's ends take along its top, besides its label.
    private func endRoom(level: Int) -> CGFloat {
        let corners = 2 * min(cornerRadius, height(ofLevel: level))
        switch style {
        case .square: return corners + 8
        case .round: return 24
        case .slanted: return corners + 2 * (4 + 2 * CGFloat(level)) + 8
        }
    }

    /// Each arc's height: by its level, or for the round style as high as it must be to clear what it spans.
    private func arcHeights(of layout: DependencyArcsLayout, tree: SentenceTree, font: NSFont) -> [CGFloat] {
        guard style == .round else { return layout.arcs.map { height(ofLevel: $0.level) } }
        let arcs = layout.arcs.map { arc in
            RoundArcs.Arc(left: min(arc.headX, arc.dependentX), right: max(arc.headX, arc.dependentX),
                          labelWidth: Double(NSAttributedString(string: tree.tokens[arc.dependent].relation,
                                                                attributes: [.font: font]).size().width))
        }
        return RoundArcs.heights(of: arcs, labelHeight: Double(labelHeight)).map { CGFloat($0) }
    }

    /// The layout with room for every arc's label on its top: where a label is wider than the arc's flat top, the gap
    /// after the arc's left word grows by what is missing, and the words are placed again (a few rounds settle it).
    private func makeLayout(widths: [Double], heads: [Int?], labels: [String], font: NSFont) -> DependencyArcsLayout {
        let labelWidths = labels.map { Double(NSAttributedString(string: $0, attributes: [.font: font]).size().width) }
        // The slanted style's ends come together in a word: closer than the others'.
        let spacing: Double = style == .slanted ? 3 : 6
        var gaps = [Double](repeating: 12, count: max(widths.count - 1, 0))
        var layout = DependencyArcsLayout(widths: widths, heads: heads, gaps: gaps, anchorSpacing: spacing)
        for _ in 0..<4 {
            var grew = false
            for arc in layout.arcs {
                let missing = labelWidths[arc.dependent] + Double(endRoom(level: arc.level)) - abs(arc.headX - arc.dependentX)
                if missing > 0.5, gaps.indices.contains(arc.left) {
                    gaps[arc.left] += ceil(missing)
                    grew = true
                }
            }
            guard grew else { break }
            layout = DependencyArcsLayout(widths: widths, heads: heads, gaps: gaps, anchorSpacing: spacing)
        }
        return layout
    }

    private func invalidMessage(for tree: SentenceTree, font: NSFont) -> NSAttributedString {
        NSAttributedString(
            string: "This sentence\u{2019}s parse tree is invalid. " + (tree.problemDescription ?? ""),
            attributes: [.font: NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask),
                         .foregroundColor: NSColor.secondaryLabelColor])
    }

    private func wordRect(_ item: Placed, _ index: Int) -> NSRect {
        NSRect(x: Self.margin + item.offset + CGFloat(item.layout.wordX[index]), y: Self.margin + arcsHeight,
               width: CGFloat(item.layout.widths[index]), height: wordHeight + labelsHeight)
    }

    // MARK: Tooltips

    /// The words' tooltips: the view is their owner (a tooltip's owner is not retained, so a string as the owner is
    /// freed before the tooltip shows, and AppKit crashes on it).
    private(set) var toolTips: [(rect: NSRect, text: String, selection: TokenSelection)] = []

    private func rebuildToolTips() {
        removeAllToolTips()
        toolTips = placed.enumerated().flatMap { sentence, item in
            item.tree.tokens.indices.map {
                (wordRect(item, $0), Self.toolTip(for: $0, in: item.tree), TokenSelection(sentence: sentence, token: $0))
            }
        }
        for tip in toolTips { addToolTip(tip.rect, owner: self, userData: nil) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        toolTips.first { $0.rect.contains(point) }?.text ?? ""
    }

    /// A word's form; its lemma, tag, relation and head; its features (the arcs and the tree alike).
    static func toolTip(for index: Int, in tree: SentenceTree) -> String {
        let token = tree.tokens[index]
        var first = [token.attributes["lemma"], token.attributes["upos"], token.relation]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
        if let head = token.head { first += " \u{2192} " + tree.tokens[head].form }
        return [token.form, first, token.attributes["feats"] ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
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

    /// The highlight of a picked word's box.
    static func drawSelection(around rect: NSRect, on canvas: TreeCanvas) {
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: -3, dy: -2), xRadius: 4, yRadius: 4)
        canvas.fill(path, colour: NSColor.selectedContentBackgroundColor.withAlphaComponent(0.15))
        canvas.stroke(path, colour: .selectedContentBackgroundColor, width: 1.5)
    }

    // MARK: Colours

    /// The colours of the hit's words, which the drawing's own colours keep clear of (`TreeColors`).
    static func hitColours(of trees: [SentenceTree], colourNodes: Bool) -> [NSColor] {
        var colours = [AppSettings.shared.matchColor]
        if colourNodes {
            let nodes = Set(trees.flatMap { $0.tokens.compactMap { $0.isMatch ? $0.node : nil } })
            colours += nodes.sorted().map(NodeColors.color(at:))
        }
        return colours
    }

    /// A word in the words' colour, unless it is matched (its own colour then).
    static func recoloured(_ word: NSAttributedString, isMatch: Bool, colours: TreeColors) -> NSAttributedString {
        guard !isMatch, word.length > 0 else { return word }
        let copy = NSMutableAttributedString(attributedString: word)
        copy.addAttribute(.foregroundColor, value: colours.words, range: NSRange(location: 0, length: copy.length))
        return copy
    }

    /// A label under a word in its colour: the relation's, or the other labels'.
    static func coloured(_ label: NSAttributedString, attribute: String, colours: TreeColors) -> NSAttributedString {
        let copy = NSMutableAttributedString(attributedString: label)
        copy.addAttribute(.foregroundColor, value: attribute == "deprel" ? colours.relations : colours.labels,
                          range: NSRange(location: 0, length: copy.length))
        return copy
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        render(on: AppKitTreeCanvas())
    }

    /// The drawing, on the screen or into a file (`TreeDrawingExport`).
    func render(on canvas: TreeCanvas) {
        let font = labelFont
        let base = Self.margin + arcsHeight - 2
        let colours = TreeColors.current(avoiding: Self.hitColours(of: trees, colourNodes: colourNodes))
        for (sentence, item) in placed.enumerated() {
            let left = Self.margin + item.offset
            let tokens = item.tree.tokens
            for index in item.words.indices {
                let rect = wordRect(item, index)
                if selection == TokenSelection(sentence: sentence, token: index) {
                    Self.drawSelection(around: rect, on: canvas)
                }
                let word = Self.recoloured(item.words[index], isMatch: tokens[index].isMatch, colours: colours)
                canvas.draw(word, at: NSPoint(x: rect.midX - word.size().width / 2, y: rect.minY))
                for (line, label) in item.labels[index].enumerated() {
                    let text = Self.coloured(label, attribute: labelAttributes[line], colours: colours)
                    canvas.draw(text, at: NSPoint(x: rect.midX - text.size().width / 2,
                                                  y: rect.minY + wordHeight + CGFloat(line) * labelHeight))
                }
            }
            guard item.tree.isValid else {
                let message = invalidMessage(for: item.tree, font: font)
                canvas.draw(message, at: NSPoint(x: left, y: Self.margin + arcsHeight - 4 - ceil(message.size().height) - 4))
                continue
            }
            for (index, arc) in item.layout.arcs.enumerated() {
                // An arc between two matched words in the match colour, its relation too.
                let both = tokens[arc.dependent].isMatch && tokens[arc.head].isMatch
                drawArc(on: canvas, from: left + CGFloat(arc.headX), to: left + CGFloat(arc.dependentX), base: base, level: arc.level,
                        height: item.arcHeights[index],
                        label: tokens[arc.dependent].relation, font: font,
                        colour: both ? AppSettings.shared.matchColor : colours.edges,
                        labelColour: both ? AppSettings.shared.matchColor : colours.relations)
            }
            for root in item.layout.roots {
                let x = left + CGFloat(root.x)
                let top = base - item.rootHeight
                let relation = tokens[root.index].relation
                let label = NSAttributedString(string: relation.isEmpty ? "root" : relation,
                                               attributes: [.font: font, .foregroundColor: colours.relations])
                let size = label.size()
                canvas.draw(label, at: NSPoint(x: x - size.width / 2, y: top - size.height / 2))
                let path = NSBezierPath()
                path.move(to: NSPoint(x: x, y: top + size.height / 2))
                path.line(to: NSPoint(x: x, y: base))
                canvas.stroke(path, colour: colours.edges, width: 1)
                drawArrowhead(on: canvas, at: NSPoint(x: x, y: base), from: NSPoint(x: x, y: top), colour: colours.edges)
            }
        }
    }

    /// An arc from the head up to its top, `height` above the line, and down to the dependent, with an arrowhead there,
    /// in the style chosen; the label in a gap of the top.
    private func drawArc(on canvas: TreeCanvas, from head: CGFloat, to dependent: CGFloat, base: CGFloat, level: Int, height: CGFloat,
                         label: String, font: NSFont, colour: NSColor, labelColour: NSColor) {
        let text = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: labelColour])
        let size = text.size()
        let top = base - height
        let middle = (head + dependent) / 2
        let span = abs(dependent - head)
        let direction: CGFloat = dependent >= head ? 1 : -1
        let path = NSBezierPath()
        path.move(to: NSPoint(x: head, y: base))
        // Where the last stretch into the dependent comes from, for the arrowhead's direction.
        var lastFrom = NSPoint(x: dependent, y: top)
        // A corner at `point` towards `next`: rounded (`appendArc` runs a line to where the curve starts), or sharp.
        func corner(_ point: NSPoint, towards next: NSPoint, radius: CGFloat) {
            if radius > 0.5 { path.appendArc(from: point, to: next, radius: radius) } else { path.line(to: point) }
        }
        switch style {
        case .square:
            let radius = cornerRadius(height: height, span: span)
            corner(NSPoint(x: head, y: top), towards: NSPoint(x: dependent, y: top), radius: radius)
            corner(NSPoint(x: dependent, y: top), towards: NSPoint(x: dependent, y: base), radius: radius)
            path.line(to: NSPoint(x: dependent, y: base))
        case .round:
            // Half an ellipse: two quarters, each a cubic (the usual 0.5523 handles).
            let k: CGFloat = 0.5523
            let rx = (dependent - head) / 2
            path.curve(to: NSPoint(x: middle, y: top), controlPoint1: NSPoint(x: head, y: base - k * height),
                       controlPoint2: NSPoint(x: middle - k * rx, y: top))
            path.curve(to: NSPoint(x: dependent, y: base), controlPoint1: NSPoint(x: middle + k * rx, y: top),
                       controlPoint2: NSPoint(x: dependent, y: base - k * height))
        case .slanted:
            let lean = slant(level: level, span: span)
            // Rounder corners need room along the top and up the side: a little less than the square's.
            let radius = min(cornerRadius(height: height, span: span - 2 * lean), height * 0.7)
            let headTop = NSPoint(x: head + direction * lean, y: top)
            let dependentTop = NSPoint(x: dependent - direction * lean, y: top)
            corner(headTop, towards: dependentTop, radius: radius)
            corner(dependentTop, towards: NSPoint(x: dependent, y: base), radius: radius)
            path.line(to: NSPoint(x: dependent, y: base))
            lastFrom = dependentTop
        }
        let labelRect = NSRect(x: middle - size.width / 2, y: top - size.height / 2, width: size.width, height: size.height)
        // The label in a gap of the line.
        canvas.stroke(path, colour: colour, width: 1, outside: labelRect.insetBy(dx: -3, dy: 0))
        canvas.draw(text, at: labelRect.origin)
        drawArrowhead(on: canvas, at: NSPoint(x: dependent, y: base), from: lastFrom, colour: colour)
    }

    /// A small filled triangle with its tip at `point`, pointing along the line from `from`.
    private func drawArrowhead(on canvas: TreeCanvas, at point: NSPoint, from: NSPoint, colour: NSColor) {
        let dx = point.x - from.x, dy = point.y - from.y
        let length = max((dx * dx + dy * dy).squareRoot(), 0.001)
        let (ux, uy) = (dx / length, dy / length)
        let back = NSPoint(x: point.x - 5 * ux, y: point.y - 5 * uy)
        let path = NSBezierPath()
        path.move(to: point)
        path.line(to: NSPoint(x: back.x - 3 * uy, y: back.y + 3 * ux))
        path.line(to: NSPoint(x: back.x + 3 * uy, y: back.y - 3 * ux))
        path.close()
        canvas.fill(path, colour: colour)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
