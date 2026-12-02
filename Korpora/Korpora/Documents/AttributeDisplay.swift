import Foundation

/// Which attributes of a word to show beside it, and how: always (`inline`) or in its tooltip.
struct AttributePlacement: Codable, Equatable {
    var inline: [String] = []
    var tooltip: [String] = []

    var isEmpty: Bool { inline.isEmpty && tooltip.isEmpty }
}

/// What the concordance shows beside the words of each part of a line (docs/concordance-nodes.md): one placement for
/// the match, optionally another for the context (left and right words), and optionally one for the word each token
/// of the query matched. A part with none of its own *follows the match* - which is every part, in a document made
/// before this existed.
struct AttributeDisplay: Equatable {
    var match = AttributePlacement()
    /// nil: the context shows what the match does.
    var context: AttributePlacement?
    /// By `QueryNode.index`; a node that is absent shows what the match does.
    var nodes: [Int: AttributePlacement] = [:]

    var effectiveContext: AttributePlacement { context ?? match }

    /// Every attribute any part shows - what has to be fetched with the lines.
    var allAttributes: [String] {
        var seen = Set<String>()
        let placements = [match] + (context.map { [$0] } ?? []) + nodes.keys.sorted().compactMap { nodes[$0] }
        return placements.flatMap { $0.inline + $0.tooltip }.filter { seen.insert($0).inserted }
    }

    /// Whether any part shows an attribute beside its words (what an export includes when asked to).
    var hasInline: Bool {
        !match.inline.isEmpty || !(context?.inline.isEmpty ?? true) || nodes.values.contains { !$0.inline.isEmpty }
    }

    /// The same with every attribute `isAvailable` refuses taken out (a corpus that no longer has it).
    func keeping(_ isAvailable: (String) -> Bool) -> AttributeDisplay {
        func keep(_ placement: AttributePlacement) -> AttributePlacement {
            AttributePlacement(inline: placement.inline.filter(isAvailable), tooltip: placement.tooltip.filter(isAvailable))
        }
        return AttributeDisplay(match: keep(match), context: context.map(keep), nodes: nodes.mapValues(keep))
    }
}
