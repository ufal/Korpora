import Cocoa

/// A single Left/Match/Right cell - monospaced, with the matched span in
/// bold accent color, mirroring the KWIC styling from the earlier SwiftUI
/// prototype (`ContentView.KWICRow`).
final class KWICCellView: NSTableCellView {
    enum Style { case plain, highlighted }

    private let label = NSTextField(labelWithString: "")

    // Current content, kept around so mouse-tracking callbacks can hit-test
    // against it - see `updateTrackingAreas`/`mouseMoved`/`mouseEntered`.
    private var displayLine = KWICDisplayLine(segments: [], tokenTooltips: [])
    private var alignment: NSTextAlignment = .left
    private var style: Style = .plain
    private var language: String?
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    private func setUp() {
        label.translatesAutoresizingMaskIntoConstraints = false
        label.isBordered = false
        label.isEditable = false
        label.drawsBackground = false
        // Belt and suspenders against wrapping-driven row-height blowup
        // (see `configure`'s paragraph-style comment) - forces single-line
        // rendering regardless of what's ever assigned to
        // `attributedStringValue` in the future, not just today's code path.
        label.maximumNumberOfLines = 1
        addSubview(label)
        textField = label
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    /// The inset the label sits at from the cell's own edges (see the
    /// leading/trailing constraints above) - needed to convert a
    /// cell-relative mouse point into a label-relative one before calling
    /// `tokenTooltip(for:alignment:style:labelWidth:at:)`.
    static let labelInset: CGFloat = 4

    /// `displayLine.segments` (see `KWICFormatter.displayLine`) are combined
    /// into one attributed string - `.word` segments get the column's own
    /// `style` (plus a per-script font override, if configured - see
    /// `wordFont`), `.secondaryAttribute` segments always render in
    /// `AppSettings.shared.positionalAttributeColor` at the plain
    /// (non-bold) base font regardless of `style`, so an inline attribute
    /// reads as clearly secondary even in the bold/accent-colored KWIC
    /// column.
    /// `colourNodes`: a word that matched a token of the query is drawn in that token's colour (`NodeColors`) rather
    /// than the match colour (docs/concordance-nodes.md).
    func configure(displayLine: KWICDisplayLine, alignment: NSTextAlignment, style: Style, language: String? = nil,
                   colourNodes: Bool = false) {
        wantsLayer = false
        layer?.backgroundColor = nil
        label.alignment = alignment
        label.lineBreakMode = alignment == .right ? .byTruncatingHead : .byTruncatingTail
        label.attributedStringValue = Self.attributedString(
            for: displayLine.segments, alignment: alignment, style: style, language: language, colourNodes: colourNodes)

        self.language = language
        self.displayLine = displayLine
        self.alignment = alignment
        self.style = style
    }

    /// `text` (tokens separated by spaces) with each word in its script's font and size, the way a line of the
    /// table is drawn: a word of digits or punctuation takes the script of the word before it.
    static func styledText(
        _ text: String, bold: Bool, color: NSColor, paragraphStyle: NSParagraphStyle? = nil, language: String? = nil
    ) -> NSAttributedString {
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        let segments = words.map { KWICDisplaySegment(text: $0, kind: .word) }
        let scripts = wordScripts(of: segments)
        let result = NSMutableAttributedString()
        for (index, word) in words.enumerated() {
            let (font, language) = ScriptFontResolver.shared.font(for: scripts[index], sample: word, language: language, bold: bold)
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            if let paragraphStyle { attributes[.paragraphStyle] = paragraphStyle }
            if let language { attributes[.languageIdentifier] = language }
            if index > 0 {
                var space = attributes
                space[.languageIdentifier] = nil
                result.append(NSAttributedString(string: " ", attributes: space))
            }
            result.append(NSAttributedString(string: word, attributes: attributes))
        }
        return result
    }

    /// The inline "Extended Context" display mode (see
    /// `ConcordanceViewController`'s row-view overlay) needs one
    /// continuous, word-wrapped paragraph spanning the whole row - not
    /// three separate Left/Match/Right strings - so the match reads as
    /// part of a normal sentence rather than as three disconnected
    /// fragments. Lives here (not on the overlay field itself) purely to
    /// reuse this file's font/color conventions.
    static func extendedContextParagraph(before: String, match: String, after: String, language: String? = nil,
                                         matchNodes: [Int?] = []) -> NSAttributedString {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byWordWrapping
        paragraphStyle.alignment = .left

        let result = NSMutableAttributedString()
        func append(_ text: String, bold: Bool, color: NSColor) {
            guard !text.isEmpty else { return }
            if result.length > 0 {
                result.append(NSAttributedString(
                    string: " ", attributes: [.font: AppSettings.shared.resultsFont, .paragraphStyle: paragraphStyle]))
            }
            result.append(styledText(text, bold: bold, color: color, paragraphStyle: paragraphStyle, language: language))
        }
        append(before, bold: false, color: .labelColor)
        if !match.isEmpty {
            if result.length > 0 {
                result.append(NSAttributedString(
                    string: " ", attributes: [.font: AppSettings.shared.resultsFont, .paragraphStyle: paragraphStyle]))
            }
            result.append(styledMatch(match, nodes: matchNodes, paragraphStyle: paragraphStyle, language: language))
        }
        append(after, bold: false, color: .labelColor)
        return result
    }

    /// The match as `styledText` draws it (bold, in the match colour) - or, when its words are known to belong to the
    /// tokens of a query of two or more and the setting is on, each of those words in its token's colour and a word
    /// between them as plain context, as in the table's match column (docs/concordance-nodes.md).
    static func styledMatch(_ match: String, nodes: [Int?], paragraphStyle: NSParagraphStyle? = nil,
                            language: String? = nil) -> NSAttributedString {
        let whole = styledText(match, bold: true, color: AppSettings.shared.matchColor,
                               paragraphStyle: paragraphStyle, language: language)
        guard AppSettings.shared.coloursQueryNodes, nodes.contains(where: { $0 != nil }) else { return whole }
        let result = NSMutableAttributedString(attributedString: whole)
        var location = 0
        for (index, word) in match.split(separator: " ", omittingEmptySubsequences: true).enumerated() {
            let range = NSRange(location: location, length: (String(word) as NSString).length)
            location += range.length + 1
            if nodes.indices.contains(index), let node = nodes[index] {
                result.addAttribute(.foregroundColor, value: NodeColors.color(at: node), range: range)
            } else {
                result.addAttribute(.foregroundColor, value: NSColor.labelColor, range: range)
                if let font = result.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont {
                    result.addAttribute(
                        .font, value: NSFontManager.shared.convert(font, toNotHaveTrait: .boldFontMask), range: range)
                }
            }
        }
        return result
    }

    /// The height `paragraph` (from `extendedContextParagraph`) needs to
    /// word-wrap within `width` - shared by `ConcordanceViewController
    /// .tableView(_:heightOfRow:)` so the row is sized to exactly match
    /// what the overlay is about to render, not a guess.
    static func extendedContextHeight(for paragraph: NSAttributedString, width: CGFloat) -> CGFloat {
        guard paragraph.length > 0 else { return 0 }
        let bounding = paragraph.boundingRect(
            with: NSSize(width: max(width, 10), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        return ceil(bounding.height)
    }

    /// Per-token hover tooltips via manual mouse tracking - see
    /// docs/project-plan.md's Phase 5.3 writeup for the full diagnostic
    /// history (an `NSTableViewDelegate`-based attempt never fired for this
    /// view-based table; a whole-line `.toolTip`-only approach was also
    /// tried and hit the exact same "doesn't show until one app-switch
    /// after launch" quirk, ruling out the tooltip mechanism itself as the
    /// cause). Kept as the per-token version since it's strictly better UX
    /// once that quirk resolves itself (by user action or an OS update) and
    /// reverting to whole-line bought nothing.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        // `.inVisibleRect` keeps this in sync with the view's *current*
        // bounds automatically (including after later resizes), so the
        // `rect: .zero` here is just a placeholder - AppKit ignores it in
        // favor of tracking the live visible rect. `.activeAlways`, not
        // `.activeInKeyWindow` - doesn't fix the known launch-time quirk
        // (see above) but is still the more correct/robust choice
        // regardless, since it doesn't depend on window/app active-state
        // detection at all once hover does start working.
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updateToolTip(for: event)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        updateToolTip(for: event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        toolTip = nil
    }

    private func updateToolTip(for event: NSEvent) {
        guard !displayLine.tokenTooltips.isEmpty else {
            toolTip = nil
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        let labelWidth = max(bounds.width - Self.labelInset * 2, 0)
        toolTip = Self.tokenTooltip(
            for: displayLine, alignment: alignment, style: style,
            labelWidth: labelWidth, at: point.x - Self.labelInset, language: language)?.text
    }

    /// Locates whichever token (if any) covers horizontal position `x`
    /// (relative to the label's own left edge, i.e. already adjusted for
    /// `labelInset`) within `displayLine`, rendered at `labelWidth` with
    /// the given `alignment`/`style` - returns its tooltip text.
    ///
    /// Sums individually-measured segment widths rather than measuring the
    /// whole string at once - accurate for this app's monospaced results
    /// font (every character/weight shares one advance width, so the sum
    /// matches how the whole string actually lays out); not exact for a
    /// proportional font, and not adjusted for truncation when the
    /// rendered text is wider than the cell - a token past the truncated
    /// "…" can't be hovered precisely either way, since its glyphs were
    /// never drawn.
    static func tokenTooltip(
        for displayLine: KWICDisplayLine, alignment: NSTextAlignment, style: Style,
        labelWidth: CGFloat, at x: CGFloat, language: String? = nil
    ) -> (text: String, rect: CGRect)? {
        guard !displayLine.tokenTooltips.isEmpty else { return nil }

        let scripts = wordScripts(of: displayLine.segments)
        let segmentWidths = displayLine.segments.indices.map { width(of: displayLine.segments[$0], script: scripts[$0], style: style, language: language) }
        var segmentStartX: [CGFloat] = []
        var cursor: CGFloat = 0
        for segmentWidth in segmentWidths {
            segmentStartX.append(cursor)
            cursor += segmentWidth
        }
        let totalWidth = cursor
        let originX: CGFloat
        switch alignment {
        case .right: originX = labelWidth - totalWidth
        case .center: originX = (labelWidth - totalWidth) / 2
        default: originX = 0
        }

        for tooltip in displayLine.tokenTooltips {
            guard let first = tooltip.segmentRange.first, let last = tooltip.segmentRange.last,
                  segmentStartX.indices.contains(first), segmentWidths.indices.contains(last) else { continue }
            let startX = originX + segmentStartX[first]
            let endX = originX + segmentStartX[last] + segmentWidths[last]
            guard x >= startX, x < endX else { continue }
            return (tooltip.text, CGRect(x: startX, y: 0, width: endX - startX, height: 1))
        }
        return nil
    }

    private static func width(of segment: KWICDisplaySegment, script: UnicodeScript, style: Style, language: String?) -> CGFloat {
        let font: NSFont = segment.kind == .secondaryAttribute
            ? AppSettings.shared.resultsFont
            : wordFont(for: segment, script: script, style: Self.style(of: segment, in: style), language: language).font
        return NSAttributedString(string: segment.text, attributes: [.font: font]).size().width
    }

    /// The script each segment is drawn in. A token of digits or punctuation takes the script of the token before
    /// it, or after it at the start of a line, so a `\u{FF0C}` or a year inside Chinese text is not drawn at the Latin
    /// size. Secondary attributes (lemma, tag) are always Latin.
    static func wordScripts(of segments: [KWICDisplaySegment]) -> [UnicodeScript] {
        var own: [UnicodeScript?] = segments.map { segment in
            guard segment.kind != .secondaryAttribute else { return nil }
            let script = UnicodeScript.dominant(in: segment.text)
            return script.isNeutral ? nil : script
        }
        var last: UnicodeScript?
        for index in own.indices where segments[index].kind != .secondaryAttribute {
            if let script = own[index] { last = script } else { own[index] = last }
        }
        var next: UnicodeScript?
        for index in own.indices.reversed() where segments[index].kind != .secondaryAttribute {
            if let script = own[index] { next = script } else { own[index] = next }
        }
        return own.map { $0 ?? .latin }
    }

    /// The style a segment is drawn in: the column's, except that a word the match column holds without it being
    /// matched is plain.
    static func style(of segment: KWICDisplaySegment, in style: Style) -> Style {
        style == .highlighted && !segment.isMatch ? .plain : style
    }

    /// The font of a token (not of a secondary attribute): the one the settings give its script, at that
    /// script's size, and the language tag to put on it. `ScriptFontResolver` keeps the fonts, so this is a
    /// lookup, not a font creation, per token.
    private static func wordFont(for segment: KWICDisplaySegment, script: UnicodeScript, style: Style, language: String?)
        -> (font: NSFont, language: String?) {
        ScriptFontResolver.shared.font(
            for: script, sample: segment.text, language: language, bold: style == .highlighted)
    }

    /// NSTextField.attributedStringValue does NOT pick up the field's own
    /// `lineBreakMode`/`alignment` properties the way `.stringValue` does -
    /// without an explicit paragraph style baked into the string itself, it
    /// silently falls back to wrapping. That blew up each row's actual
    /// rendered height past what the table view allocated for it, producing
    /// cumulative overlapping/ghosting further down the table (screenshot,
    /// 2026-09-07). Baking the paragraph style into the string itself,
    /// rather than relying on the field's properties, is the fix.
    private static func attributedString(
        for segments: [KWICDisplaySegment], alignment: NSTextAlignment, style: Style, language: String? = nil,
        colourNodes: Bool = false
    ) -> NSAttributedString {
        let baseFont = AppSettings.shared.resultsFont
        let scripts = wordScripts(of: segments)
        let matchColor = AppSettings.shared.matchColor
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = alignment == .right ? .byTruncatingHead : .byTruncatingTail
        paragraphStyle.alignment = alignment

        let attributed = NSMutableAttributedString()
        for (index, segment) in segments.enumerated() {
            var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraphStyle]
            if segment.kind == .secondaryAttribute {
                attributes[.font] = baseFont
                attributes[.foregroundColor] = AppSettings.shared.positionalAttributeColor
            } else {
                // A word between the matched tokens that isn't one of them reads as context.
                let own = Self.style(of: segment, in: style)
                let (font, language) = wordFont(for: segment, script: scripts[index], style: own, language: language)
                attributes[.font] = font
                if own == .highlighted, colourNodes, let node = segment.node {
                    attributes[.foregroundColor] = NodeColors.color(at: node)
                } else {
                    attributes[.foregroundColor] = own == .highlighted ? matchColor : NSColor.labelColor
                }
                if let language { attributes[.languageIdentifier] = language }
            }
            attributed.append(NSAttributedString(string: segment.text, attributes: attributes))
        }
        return attributed
    }

    /// A small colored badge for the leading "Group" column - table-native
    /// (a narrow tinted column), rather than repainting the whole row.
    func configureGroup(_ group: Int) {
        label.alignment = .center
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        guard group > 0 else {
            label.stringValue = ""
            wantsLayer = false
            layer?.backgroundColor = nil
            return
        }
        label.stringValue = "\(group)"
        label.textColor = .white
        wantsLayer = true
        layer?.backgroundColor = Self.color(forGroup: group).cgColor
        layer?.cornerRadius = 4
    }

    private static func color(forGroup group: Int) -> NSColor {
        let palette: [NSColor] = [
            .systemRed, .systemOrange, .systemYellow, .systemGreen, .systemTeal,
            .systemBlue, .systemPurple, .systemPink, .systemBrown,
        ]
        return palette[(group - 1) % palette.count]
    }

    /// The "Doc" column - one structural attribute value (e.g.
    /// "doc.title"), constant for the whole line, so styled as a small
    /// secondary label (like `configureGroup`'s badge) rather than routed
    /// through `KWICFormatter`'s per-token segment machinery.
    func configureStructuralInfo(_ value: String) {
        wantsLayer = false
        layer?.backgroundColor = nil
        label.alignment = .left
        label.lineBreakMode = .byTruncatingTail
        label.font = .systemFont(ofSize: 11)
        label.textColor = AppSettings.shared.structuralAttributeColor
        label.stringValue = value
        toolTip = value == ConcordanceDocument.regionUnavailable
            ? "pando can\u{2019}t yet look up this value for shuffled or sampled hits of a result this large. "
                + "Sort the result, or leave it in order, to see it."
            : nil
    }
}
