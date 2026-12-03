import AppKit

/// The colours of a dependency drawing (the arcs and the tree, docs/trees.md): the words, the labels under them, the
/// relations (on an arc, or under a word in the tree), the edges and the nodes. Each is a setting (Settings > Trees); the
/// defaults keep clear of the query nodes' palette (`NodeColors`) and the match's red. Where one of them comes too close to a colour the hit's words are drawn in (the match
/// colour, a node's colour, or a colour the user chose), it gives way to the first of `alternatives` that is clear of all of
/// them, so a relation is never in the blue of the first node.
struct TreeColors {
    var words: NSColor
    /// The attributes under a word, but the relation (which is in `relations` wherever it is).
    var labels: NSColor
    var relations: NSColor
    var edges: NSColor
    var nodes: NSColor

    // The defaults, light and dark.
    static let defaultWords = NSColor.labelColor
    static let defaultLabels = NSColor.secondaryLabelColor
    /// Dark gold: no node is yellow.
    static let defaultRelations = dynamic(light: (0.62, 0.45, 0.00), dark: (0.93, 0.76, 0.32))
    /// Slate grey.
    static let defaultEdges = dynamic(light: (0.50, 0.56, 0.63), dark: (0.56, 0.63, 0.71))
    static let defaultNodes = dynamic(light: (0.45, 0.45, 0.47), dark: (0.68, 0.68, 0.70))

    /// What a colour too close to the hit's gives way to, in order (each far from the palette's hues).
    static let alternatives: [NSColor] = [
        defaultRelations, defaultEdges, dynamic(light: (0.40, 0.48, 0.10), dark: (0.70, 0.80, 0.35)),
        .secondaryLabelColor, .labelColor,
    ]

    /// The colours set in Settings, each kept clear of `avoiding` (the colours of the hit's words).
    static func current(avoiding used: [NSColor], settings: AppSettings = .shared) -> TreeColors {
        TreeColors(words: clear(settings.treeWordColor, of: used),
                   labels: clear(settings.treeLabelColor, of: used),
                   relations: clear(settings.treeRelationColor, of: used),
                   edges: clear(settings.treeEdgeColor, of: used),
                   nodes: clear(settings.treeNodeColor, of: used))
    }

    /// `colour`, or the first alternative not too close to any of `used` (resolved in the current appearance).
    static func clear(_ colour: NSColor, of used: [NSColor]) -> NSColor {
        func isClear(_ candidate: NSColor) -> Bool { used.allSatisfy { distance(candidate, $0) >= 0.2 } }
        if isClear(colour) { return colour }
        return alternatives.first(where: isClear) ?? colour
    }

    /// How far apart two colours look, roughly: the distance of their sRGB components (0 the same, about 1.7 at most).
    static func distance(_ a: NSColor, _ b: NSColor) -> CGFloat {
        guard let a = a.usingColorSpace(.sRGB), let b = b.usingColorSpace(.sRGB) else { return 1 }
        let dr = a.redComponent - b.redComponent, dg = a.greenComponent - b.greenComponent
        let db = a.blueComponent - b.blueComponent
        return (dr * dr + dg * dg + db * db).squareRoot()
    }

    private static func dynamic(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> NSColor {
        NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
        }
    }
}
