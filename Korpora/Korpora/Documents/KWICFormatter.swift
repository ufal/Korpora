import Foundation
import KorporaEngine

/// One piece of a KWIC cell's inline display - either a token's main word
/// text/inter-token space, or one of its secondary-attribute values, so a
/// caller can render them with different styling (e.g. secondary
/// attributes in a muted color) without this file depending on AppKit.
struct KWICDisplaySegment: Equatable {
    enum Kind: Equatable { case word, secondaryAttribute }
    let text: String
    let kind: Kind
    /// False for a word (and the spaces around it) between the matched tokens that is not one of them.
    let isMatch: Bool
    /// The query token (`QueryNode.index`) this word matched, when it is known (docs/concordance-nodes.md).
    let node: Int?

    init(text: String, kind: Kind, isMatch: Bool = true, node: Int? = nil) {
        self.text = text
        self.kind = kind
        self.isMatch = isMatch
        self.node = node
    }
}

/// One token's hover-tooltip text, located by which of `KWICDisplayLine
/// .segments` it covers (always a contiguous run: that token's word
/// segment, plus its secondary-attribute suffix segment if it has one) -
/// lets a view layer map a hovered screen position to a segment, then to
/// this range, then to *this specific token's* tooltip, rather than
/// showing one combined tooltip for the whole cell regardless of which
/// word the mouse is actually over.
struct KWICTokenTooltip: Equatable {
    let segmentRange: Range<Int>
    let text: String
}

/// `segments` is what's rendered; `tokenTooltips` locates each token's
/// hover text within that same segment list, computed in the same pass so
/// the two can never drift out of alignment with each other.
struct KWICDisplayLine: Equatable {
    let segments: [KWICDisplaySegment]
    let tokenTooltips: [KWICTokenTooltip]
}

/// Pure formatting logic for turning a `KWICLine` segment's tokens into what
/// `KWICCellView` actually displays - kept separate from both
/// `KorporaEngine.KWICToken` (an engine-layer model with no display opinion)
/// and `KWICCellView` (an AppKit view with no formatting opinion), so it's
/// unit-testable without either a live corpus or a window.
///
/// Inline and tooltip display are independent per attribute, not an
/// either/or mode for the whole document - e.g. "tag" inline and "lemma"
/// only on hover, at the same time, is a real combination a user asked for
/// (KonText separates "corpus view" attribute placement per attribute
/// too). `ConcordanceDocument.inlineAttributes`/`.tooltipAttributes` are
/// the two independent lists this function reads.
enum KWICFormatter {
    /// `nodeNames`, when given (the names of the query's tokens, by index), puts "node a" at the start of the tooltip
    /// of each word that matched one, so the colour is not the only sign of which token it is.
    /// `nodePlacements` gives a word that matched a token of the query the attributes of that token instead of
    /// `inlineAttributes`/`tooltipAttributes` (docs/concordance-nodes.md).
    static func displayLine(
        for tokens: [KWICToken], inlineAttributes: [String], tooltipAttributes: [String], nodeNames: [String] = [],
        nodePlacements: [Int: AttributePlacement] = [:]
    ) -> KWICDisplayLine {
        var segments: [KWICDisplaySegment] = []
        var tooltips: [KWICTokenTooltip] = []

        func append(_ text: String, kind: KWICDisplaySegment.Kind, isMatch: Bool = true, node: Int? = nil) {
            guard !text.isEmpty else { return }
            segments.append(KWICDisplaySegment(text: text, kind: kind, isMatch: isMatch, node: node))
        }

        for (index, token) in tokens.enumerated() {
            if index > 0 {
                append(" ", kind: .word, isMatch: token.isMatch && tokens[index - 1].isMatch)
            }
            let own = token.node.flatMap { nodePlacements[$0] }
            let inlineAttributes = own?.inline ?? inlineAttributes
            let tooltipAttributes = own?.tooltip ?? tooltipAttributes
            let tokenSegmentStart = segments.count
            append(token.word, kind: .word, isMatch: token.isMatch, node: token.node)
            if !inlineAttributes.isEmpty {
                let extras = inlineAttributes.compactMap { token.secondaryAttributes[$0] }
                if !extras.isEmpty {
                    append("/" + extras.joined(separator: "/"), kind: .secondaryAttribute)
                }
            }
            var parts: [String] = []
            if let node = token.node, nodeNames.indices.contains(node) { parts.append("node \(nodeNames[node])") }
            parts += tooltipAttributes.compactMap { attribute in
                token.secondaryAttributes[attribute].map { "\(attribute): \($0)" }
            }
            if !parts.isEmpty {
                tooltips.append(KWICTokenTooltip(
                    segmentRange: tokenSegmentStart..<segments.count, text: parts.joined(separator: ", ")))
            }
        }
        return KWICDisplayLine(segments: segments, tokenTooltips: tooltips)
    }
}
