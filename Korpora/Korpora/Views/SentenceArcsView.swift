import AppKit
import KorporaEngine

/// A sentence's dependency arcs (docs/trees.md, the arcs style): the words in one line in sentence order, each word's
/// `upos` under it, an arc above the line from each head to its dependent with the relation on it, and an arrow from
/// above to the root. Positions come from `DependencyArcsLayout`; this view only measures and draws. Several sentences
/// (a hit across a boundary) stand one after another. A tree that is not valid is not drawn: its words are, with a
/// line saying why (`SentenceTree.problemDescription`).
///
/// Used under an expanded concordance line (`ConcordanceViewController`) and, later, in the tree window. Its size is
/// `intrinsicContentSize`: as wide as the sentence needs (a scroll view around it scrolls a long one sideways).
final class SentenceArcsView: NSView, NSViewToolTipOwner {
    var trees: [SentenceTree] = [] { didSet { rebuild() } }
    /// The corpus's language, for the fonts of the words (as in the concordance).
    var language: String? { didSet { rebuild() } }
    /// The names of the query's nodes when their words are drawn in the nodes' colours (two or more, setting on).
    var colourNodes = false { didSet { rebuild() } }

    override var isFlipped: Bool { true }

    // Metrics, from the results font.
    private var labelFont: NSFont {
        NSFont.systemFont(ofSize: max(AppSettings.shared.resultsFont.pointSize - 3, 9))
    }
    private static let margin: CGFloat = 6
    private static let sentenceGap: CGFloat = 36
    /// The square style's corners.
    private static let cornerRadius: CGFloat = 5
    private var style: ArcStyle { AppSettings.shared.arcStyle }
    /// The room an arc needs along the line besides its label: the square style's corners, the round style's sides
    /// (half a level each), a little for the curved style's label standing on top.
    private var labelRoom: CGFloat {
        switch style {
        case .square: 2 * Self.cornerRadius + 8
        case .round: levelHeight + 8
        case .curved: 6
        }
    }

    private struct Placed {
        var tree: SentenceTree
        var layout: DependencyArcsLayout
        var words: [NSAttributedString]
        var tags: [NSAttributedString]
        var offset: CGFloat
    }

    private var placed: [Placed] = []
    private var levelHeight: CGFloat = 16
    private var arcsHeight: CGFloat = 0
    private var wordHeight: CGFloat = 0
    private var tagHeight: CGFloat = 0
    private var contentWidth: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        NotificationCenter.default.addObserver(self, selector: #selector(settingsDidChange),
                                               name: AppSettings.didChangeNotification, object: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// The corners may have changed (the label gaps depend on them).
    @objc private func settingsDidChange() {
        let size = intrinsicContentSize
        rebuild()
        if intrinsicContentSize != size, frame.size == size { setFrameSize(intrinsicContentSize) }
    }

    /// Where the hit is along the view: the middle of its matched words (of the first sentence that has any), or the
    /// middle of the view without one. The concordance puts this under the line's match.
    var matchCentreX: CGFloat {
        for item in placed {
            let matched = item.tree.tokens.indices.filter { item.tree.tokens[$0].isMatch }
            guard let first = matched.first, let last = matched.last else { continue }
            return (wordRect(item, first).minX + wordRect(item, last).maxX) / 2
        }
        return intrinsicContentSize.width / 2
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: contentWidth + 2 * Self.margin, height: Self.margin + arcsHeight + wordHeight + tagHeight + Self.margin)
    }

    /// The height for `trees` without making a view (the concordance sizes its row with it).
    static func height(for trees: [SentenceTree], language: String?) -> CGFloat {
        let view = SentenceArcsView()
        view.language = language
        view.trees = trees
        return view.intrinsicContentSize.height
    }

    private func rebuild() {
        let font = labelFont
        let labelHeight = ceil(font.ascender - font.descender + font.leading)
        levelHeight = labelHeight + 4
        var maxLevel = 0
        var anyInvalid = false
        var x: CGFloat = 0
        placed = trees.map { tree in
            let words = tree.tokens.map { token -> NSAttributedString in
                let colour: NSColor
                if token.isMatch, colourNodes, let node = token.node {
                    colour = NodeColors.color(at: node)
                } else {
                    colour = token.isMatch ? AppSettings.shared.matchColor : .labelColor
                }
                return KWICCellView.styledText(token.form, bold: token.isMatch, color: colour, language: language)
            }
            let tags = tree.tokens.map { token in
                NSAttributedString(string: token.attributes["upos"] ?? "",
                                   attributes: [.font: font, .foregroundColor: NSColor.tertiaryLabelColor])
            }
            let widths = zip(words, tags).map { word, tag in Double(ceil(max(word.size().width, tag.size().width))) }
            let heads = tree.tokens.map(\.head)
            let layout = Self.layout(widths: widths, heads: tree.isValid ? heads : heads.map { _ in nil },
                                     labels: tree.tokens.map(\.relation), font: font, room: labelRoom)
            var advance = CGFloat(layout.width)
            if tree.isValid {
                maxLevel = max(maxLevel, layout.maxLevel)
            } else {
                anyInvalid = true
                advance = max(advance, ceil(invalidMessage(for: tree, font: font).size().width))
            }
            defer { x += advance + Self.sentenceGap }
            return Placed(tree: tree, layout: layout, words: words, tags: tags, offset: x)
        }
        contentWidth = max(x - Self.sentenceGap, 0)
        // One level more for the root arrow and its label; a message line where a tree can't be drawn.
        arcsHeight = trees.isEmpty ? 0 : CGFloat(maxLevel + 1) * levelHeight + 4
        // The curved style's labels stand on their arcs: the highest needs room above it.
        if style == .curved, maxLevel > 0 { arcsHeight += levelHeight / 2 }
        if anyInvalid { arcsHeight = max(arcsHeight, labelHeight + 12) }
        wordHeight = placed.flatMap(\.words).map { ceil($0.size().height) }.max() ?? 0
        tagHeight = placed.contains { $0.tags.contains { $0.length > 0 } } ? labelHeight : 0
        invalidateIntrinsicContentSize()
        rebuildToolTips()
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Dependency tree: " + trees.map { $0.tokens.map(\.form).joined(separator: " ") }.joined(separator: " "))
        needsDisplay = true
    }

    /// The layout with room for every arc's label on its arc: where a label is wider than the arc, the gap after the
    /// arc's left word grows by what is missing, and the words are placed again (a few rounds settle it).
    private static func layout(widths: [Double], heads: [Int?], labels: [String], font: NSFont,
                               room: CGFloat) -> DependencyArcsLayout {
        let labelWidths = labels.map { Double(NSAttributedString(string: $0, attributes: [.font: font]).size().width) }
        var gaps = [Double](repeating: 12, count: max(widths.count - 1, 0))
        var layout = DependencyArcsLayout(widths: widths, heads: heads, gaps: gaps)
        for _ in 0..<4 {
            var grew = false
            for arc in layout.arcs {
                let missing = labelWidths[arc.dependent] + Double(room) - abs(arc.headX - arc.dependentX)
                if missing > 0.5, gaps.indices.contains(arc.left) {
                    gaps[arc.left] += ceil(missing)
                    grew = true
                }
            }
            guard grew else { break }
            layout = DependencyArcsLayout(widths: widths, heads: heads, gaps: gaps)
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
               width: CGFloat(item.layout.widths[index]), height: wordHeight + tagHeight)
    }

    /// Each word's lemma, tag, relation and features on hover, as in the concordance.
    /// The words' tooltips: the view is their owner (a tooltip's owner is not retained, so a string as the owner
    /// is freed before the tooltip shows, and AppKit crashes on it).
    private(set) var toolTips: [(rect: NSRect, text: String)] = []

    private func rebuildToolTips() {
        removeAllToolTips()
        toolTips = placed.flatMap { item in
            item.tree.tokens.indices.map { (wordRect(item, $0), Self.toolTip(for: $0, in: item.tree)) }
        }
        for tip in toolTips { addToolTip(tip.rect, owner: self, userData: nil) }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        toolTips.first { $0.rect.contains(point) }?.text ?? ""
    }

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

    /// A word's form; its lemma, tag, relation and head; its features (the arcs and the tree alike).
    static func toolTip(for index: Int, in tree: SentenceTree) -> String {
        let token = tree.tokens[index]
        var first = [token.attributes["lemma"], token.attributes["upos"], token.relation]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " \u{00B7} ")
        if let head = token.head { first += " \u{2192} " + tree.tokens[head].form }
        return [token.form, first, token.attributes["feats"] ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = labelFont
        let base = Self.margin + arcsHeight - 2
        let colours = TreeColors.current(avoiding: Self.hitColours(of: trees, colourNodes: colourNodes))
        for item in placed {
            let left = Self.margin + item.offset
            for index in item.words.indices {
                let rect = wordRect(item, index)
                let word = Self.recoloured(item.words[index], isMatch: item.tree.tokens[index].isMatch, colours: colours)
                word.draw(at: NSPoint(x: rect.midX - word.size().width / 2, y: rect.minY))
                let tag = item.tags[index]
                tag.draw(at: NSPoint(x: rect.midX - tag.size().width / 2, y: rect.minY + wordHeight))
            }
            guard item.tree.isValid else {
                let message = invalidMessage(for: item.tree, font: font)
                message.draw(at: NSPoint(x: left, y: Self.margin + arcsHeight - 4 - ceil(message.size().height) - 4))
                continue
            }
            for arc in item.layout.arcs {
                let tokens = item.tree.tokens
                // An arc between two matched words in the match colour, its relation too.
                let both = tokens[arc.dependent].isMatch && tokens[arc.head].isMatch
                drawArc(from: left + CGFloat(arc.headX), to: left + CGFloat(arc.dependentX), base: base,
                        top: base - CGFloat(arc.level) * levelHeight + levelHeight / 2,
                        label: tokens[arc.dependent].relation, font: font,
                        colour: both ? AppSettings.shared.matchColor : colours.edges,
                        labelColour: both ? AppSettings.shared.matchColor : colours.relations)
            }
            for root in item.layout.roots {
                let x = left + CGFloat(root.x)
                // Above the labels standing on the highest arcs, in the curved style.
                let top = base - CGFloat(item.layout.maxLevel + 1) * levelHeight + levelHeight / 2
                    - (style == .curved && item.layout.maxLevel > 0 ? levelHeight / 2 : 0)
                let label = NSAttributedString(string: item.tree.tokens[root.index].relation.isEmpty
                                                   ? "root" : item.tree.tokens[root.index].relation,
                                               attributes: [.font: font, .foregroundColor: colours.relations])
                let size = label.size()
                label.draw(at: NSPoint(x: x - size.width / 2, y: top - size.height / 2))
                let path = NSBezierPath()
                path.move(to: NSPoint(x: x, y: top + size.height / 2))
                path.line(to: NSPoint(x: x, y: base))
                colours.edges.setStroke()
                path.lineWidth = 1
                path.stroke()
                drawArrowhead(at: NSPoint(x: x, y: base), colour: colours.edges)
            }
        }
    }

    /// An arc from the head to the dependent, its highest point at `top`, with an arrowhead at the dependent; in the
    /// style chosen (`ArcStyle`). The label is in a gap of the line at the top, or (curved) stands on the arc.
    private func drawArc(from head: CGFloat, to dependent: CGFloat, base: CGFloat, top: CGFloat, label: String,
                         font: NSFont, colour: NSColor, labelColour: NSColor) {
        let text = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: labelColour])
        let size = text.size()
        let middle = (head + dependent) / 2
        let path = NSBezierPath()
        path.move(to: NSPoint(x: head, y: base))
        var labelOrigin = NSPoint(x: middle - size.width / 2, y: top - size.height / 2)
        switch style {
        case .square:
            // Up, across, down; slightly rounded corners.
            let direction: CGFloat = dependent >= head ? 1 : -1
            let radius = min(Self.cornerRadius, abs(dependent - head) / 2, max(base - top, 0))
            path.line(to: NSPoint(x: head, y: top + radius))
            path.curve(to: NSPoint(x: head + direction * radius, y: top), controlPoint1: NSPoint(x: head, y: top),
                       controlPoint2: NSPoint(x: head, y: top))
            path.line(to: NSPoint(x: dependent - direction * radius, y: top))
            path.curve(to: NSPoint(x: dependent, y: top + radius), controlPoint1: NSPoint(x: dependent, y: top),
                       controlPoint2: NSPoint(x: dependent, y: top))
            path.line(to: NSPoint(x: dependent, y: base))
        case .round:
            // Half an ellipse standing on the line: two quarters, each a cubic (the usual 0.5523 handles).
            let k: CGFloat = 0.5523
            let rx = (dependent - head) / 2, ry = base - top
            path.curve(to: NSPoint(x: middle, y: top), controlPoint1: NSPoint(x: head, y: base - k * ry),
                       controlPoint2: NSPoint(x: middle - k * rx, y: top))
            path.curve(to: NSPoint(x: dependent, y: base), controlPoint1: NSPoint(x: middle + k * rx, y: top),
                       controlPoint2: NSPoint(x: dependent, y: base - k * ry))
        case .curved:
            // displaCy's arc: one cubic, both handles straight above the ends; its top is 3/4 of the way to them.
            let handle = base - (base - top) / 0.75
            path.curve(to: NSPoint(x: dependent, y: base), controlPoint1: NSPoint(x: head, y: handle),
                       controlPoint2: NSPoint(x: dependent, y: handle))
            labelOrigin.y = top - size.height - 1
        }
        colour.setStroke()
        path.lineWidth = 1
        NSGraphicsContext.saveGraphicsState()
        if style != .curved {
            // The label's gap: everything but the label's box (even-odd).
            let clip = NSBezierPath(rect: bounds)
            clip.append(NSBezierPath(rect: NSRect(origin: labelOrigin, size: size).insetBy(dx: -3, dy: 0)))
            clip.windingRule = .evenOdd
            clip.addClip()
        }
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
        text.draw(at: labelOrigin)
        drawArrowhead(at: NSPoint(x: dependent, y: base), colour: colour)
    }

    private func drawArrowhead(at point: NSPoint, colour: NSColor) {
        let path = NSBezierPath()
        path.move(to: point)
        path.line(to: NSPoint(x: point.x - 3, y: point.y - 5))
        path.line(to: NSPoint(x: point.x + 3, y: point.y - 5))
        path.close()
        colour.setFill()
        path.fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
