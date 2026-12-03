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
final class SentenceArcsView: NSView {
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
    /// The corners of the arcs (`AppSettings.arcCorners`): none, or a level high (each arc's own height and half its
    /// length limit it, so a low short arc is a half circle).
    private var cornerRadius: CGFloat { AppSettings.shared.arcCorners == .square ? 0 : levelHeight }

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
                                     labels: tree.tokens.map(\.relation), font: font,
                                     cornerRadius: min(cornerRadius, levelHeight / 2))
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
                               cornerRadius: CGFloat) -> DependencyArcsLayout {
        let labelWidths = labels.map { Double(NSAttributedString(string: $0, attributes: [.font: font]).size().width) }
        var gaps = [Double](repeating: 12, count: max(widths.count - 1, 0))
        var layout = DependencyArcsLayout(widths: widths, heads: heads, gaps: gaps)
        for _ in 0..<4 {
            var grew = false
            for arc in layout.arcs {
                let missing = labelWidths[arc.dependent] + 2 * Double(cornerRadius) + 8 - abs(arc.headX - arc.dependentX)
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
    private func rebuildToolTips() {
        removeAllToolTips()
        for item in placed {
            for index in item.tree.tokens.indices {
                addToolTip(wordRect(item, index), owner: Self.toolTip(for: index, in: item.tree) as NSString, userData: nil)
            }
        }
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
        for item in placed {
            let left = Self.margin + item.offset
            for index in item.words.indices {
                let rect = wordRect(item, index)
                let word = item.words[index]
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
                let colour = tokens[arc.dependent].isMatch && tokens[arc.head].isMatch
                    ? AppSettings.shared.matchColor : NSColor.secondaryLabelColor
                drawArc(from: left + CGFloat(arc.headX), to: left + CGFloat(arc.dependentX), base: base,
                        top: base - CGFloat(arc.level) * levelHeight + levelHeight / 2,
                        label: tokens[arc.dependent].relation, font: font, colour: colour)
            }
            for root in item.layout.roots {
                let x = left + CGFloat(root.x)
                let top = base - CGFloat(item.layout.maxLevel + 1) * levelHeight + levelHeight / 2
                let label = NSAttributedString(string: item.tree.tokens[root.index].relation.isEmpty
                                                   ? "root" : item.tree.tokens[root.index].relation,
                                               attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor])
                let size = label.size()
                label.draw(at: NSPoint(x: x - size.width / 2, y: top - size.height / 2))
                let path = NSBezierPath()
                path.move(to: NSPoint(x: x, y: top + size.height / 2))
                path.line(to: NSPoint(x: x, y: base))
                NSColor.secondaryLabelColor.setStroke()
                path.lineWidth = 1
                path.stroke()
                drawArrowhead(at: NSPoint(x: x, y: base), colour: .secondaryLabelColor)
            }
        }
    }

    /// Up from the head, across at `top` with the label in a gap of the line, down to the dependent with an arrowhead.
    private func drawArc(from head: CGFloat, to dependent: CGFloat, base: CGFloat, top: CGFloat, label: String,
                         font: NSFont, colour: NSColor) {
        let text = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: colour])
        let size = text.size()
        let direction: CGFloat = dependent >= head ? 1 : -1
        // Round corners give way to the label first (the layout made room for it with half a level's radius).
        let span = abs(dependent - head)
        let radius = min(cornerRadius, max((span - size.width - 6) / 2, min(cornerRadius, levelHeight / 2)),
                         span / 2, max(base - top, 0))
        let middle = (head + dependent) / 2
        let gapHalf = min(size.width / 2 + 3, max(abs(dependent - head) / 2 - radius, 0))
        let path = NSBezierPath()
        // Each corner a quarter circle (`appendArc` runs a line to where the circle starts), or a plain corner.
        func corner(at point: NSPoint, towards next: NSPoint) {
            if radius > 0.5 { path.appendArc(from: point, to: next, radius: radius) } else { path.line(to: point) }
        }
        path.move(to: NSPoint(x: head, y: base))
        corner(at: NSPoint(x: head, y: top), towards: NSPoint(x: middle, y: top))
        path.line(to: NSPoint(x: middle - direction * gapHalf, y: top))
        path.move(to: NSPoint(x: middle + direction * gapHalf, y: top))
        corner(at: NSPoint(x: dependent, y: top), towards: NSPoint(x: dependent, y: base))
        path.line(to: NSPoint(x: dependent, y: base))
        colour.setStroke()
        path.lineWidth = 1
        path.stroke()
        text.draw(at: NSPoint(x: middle - size.width / 2, y: top - size.height / 2))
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
