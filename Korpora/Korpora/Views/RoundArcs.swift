import Foundation

/// The heights of the round arcs (`ArcStyle.round`, docs/trees.md): each arc is half an ellipse standing on the line,
/// from one end to the other, as in the Quinductor paper's figures. A short arc is nearly a half circle, a longer one
/// flatter (`naturalHeight`); and each is as high as it must be to stay clear of what it spans: every arc nested in it,
/// with that arc's label at its top, never touches it. Arcs that overlap without nesting (a non-projective tree) cross,
/// as they must, but their tops stay a label apart. Pure, so the no-crossing promise is tested by sampling the curves.
enum RoundArcs {
    struct Arc: Equatable {
        /// The ends along the line, `left < right`.
        var left: Double
        var right: Double
        /// The width of its label, centred at its top.
        var labelWidth: Double

        var centre: Double { (left + right) / 2 }
        var halfWidth: Double { (right - left) / 2 }
    }

    /// A short arc about half a circle, a long one flatter.
    static func naturalHeight(halfWidth: Double, labelHeight: Double) -> Double {
        max(min(halfWidth, 1.2 * labelHeight + 0.35 * halfWidth), labelHeight * 0.75)
    }

    /// The height of the half ellipse `(centre, halfWidth, height)` at `x` (0 outside it).
    static func y(at x: Double, centre: Double, halfWidth: Double, height: Double) -> Double {
        guard halfWidth > 0 else { return 0 }
        let t = (x - centre) / halfWidth
        return t * t >= 1 ? 0 : height * (1 - t * t).squareRoot()
    }

    /// The least room between an arc and one nested in it, and between an arc and a nested arc's label.
    static let clearance = 3.0

    /// Each arc's height, in the order given: taken from the shortest up, each the larger of its natural height, a label
    /// above every arc it overlaps (so the labels at the tops don't meet), and what it takes to clear every arc nested in
    /// it and that arc's label (the height at which the ellipse passes over each sampled point of theirs).
    static func heights(of arcs: [Arc], labelHeight: Double) -> [Double] {
        var heights = [Double](repeating: 0, count: arcs.count)
        var done: [Int] = []
        let order = arcs.indices.sorted { arcs[$0].halfWidth < arcs[$1].halfWidth }
        for index in order {
            let arc = arcs[index]
            var need = naturalHeight(halfWidth: arc.halfWidth, labelHeight: labelHeight)
            // How high this arc must be to pass `above` over `x`.
            func over(_ x: Double, _ above: Double) {
                let t = (x - arc.centre) / max(arc.halfWidth, 0.001)
                need = max(need, above / max(1 - t * t, 0.0025).squareRoot())
            }
            for other in done {
                let inner = arcs[other]
                guard min(arc.right, inner.right) - max(arc.left, inner.left) > 0 else { continue }
                need = max(need, heights[other] + labelHeight + 2)
                guard inner.left >= arc.left, inner.right <= arc.right else { continue }
                let samples = 32
                for step in 0...samples {
                    let x = inner.left + (inner.right - inner.left) * Double(step) / Double(samples)
                    over(x, y(at: x, centre: inner.centre, halfWidth: inner.halfWidth, height: heights[other]) + clearance)
                }
                // The nested arc's label, a box at its top.
                let labelTop = heights[other] + labelHeight / 2 + clearance
                over(min(max(inner.centre - inner.labelWidth / 2 - clearance, arc.left), arc.right), labelTop)
                over(min(max(inner.centre + inner.labelWidth / 2 + clearance, arc.left), arc.right), labelTop)
            }
            heights[index] = need.rounded(.up)
            done.append(index)
        }
        return heights
    }
}
