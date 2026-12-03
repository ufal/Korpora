import Foundation
import Testing

@testable import Korpora

/// The round arcs' heights (docs/trees.md): an arc never touches the arcs nested in it nor their labels, on real layouts.
struct RoundArcsTests {
    /// A random projective tree over `count` words: each span's head is one of its words, the rest split around it.
    private func projectiveHeads(_ count: Int, using random: inout some RandomNumberGenerator) -> [Int?] {
        var heads = [Int?](repeating: nil, count: count)
        func attach(_ range: Range<Int>, to parent: Int?) {
            guard !range.isEmpty else { return }
            let head = Int.random(in: range, using: &random)
            heads[head] = parent
            // The words left and right of the head: in a few spans, each under the head.
            var start = range.lowerBound
            while start < head {
                let end = Int.random(in: (start + 1)...head, using: &random)
                attach(start..<end, to: head)
                start = end
            }
            start = head + 1
            while start < range.upperBound {
                let end = Int.random(in: (start + 1)...range.upperBound, using: &random)
                attach(start..<end, to: head)
                start = end
            }
        }
        attach(0..<count, to: nil)
        return heads
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state
        }
    }

    @Test func aNestedArcAndItsLabelStayUnderTheArcAroundIt() {
        var random = Seeded(state: 7)
        let labelHeight = 13.0
        for _ in 0..<200 {
            let count = Int.random(in: 2...18, using: &random)
            let widths = (0..<count).map { _ in Double.random(in: 10...70, using: &random) }
            let layout = DependencyArcsLayout(widths: widths, heads: projectiveHeads(count, using: &random), anchorSpacing: 3)
            let arcs = layout.arcs.map {
                RoundArcs.Arc(left: min($0.headX, $0.dependentX), right: max($0.headX, $0.dependentX),
                              labelWidth: Double.random(in: 10...40, using: &random))
            }
            let heights = RoundArcs.heights(of: arcs, labelHeight: labelHeight)
            for (o, outer) in arcs.enumerated() {
                for (i, inner) in arcs.enumerated() where i != o {
                    let overlap = min(outer.right, inner.right) - max(outer.left, inner.left)
                    guard overlap > 0 else { continue }
                    // A projective tree: overlapping arcs nest.
                    let nested = inner.left >= outer.left && inner.right <= outer.right
                    #expect(nested || (outer.left >= inner.left && outer.right <= inner.right))
                    guard nested else { continue }
                    for step in 0...200 {
                        let x = inner.left + (inner.right - inner.left) * Double(step) / 200
                        let below = RoundArcs.y(at: x, centre: inner.centre, halfWidth: inner.halfWidth, height: heights[i])
                        let above = RoundArcs.y(at: x, centre: outer.centre, halfWidth: outer.halfWidth, height: heights[o])
                        #expect(above >= below + 2, "arc \(o) touches arc \(i) nested in it at \(x)")
                    }
                    #expect(heights[o] >= heights[i] + labelHeight, "the labels at their tops apart")
                }
            }
        }
    }

    @Test func aShortArcIsAboutHalfACircleALongOneFlatter() {
        let short = RoundArcs.naturalHeight(halfWidth: 20, labelHeight: 13)
        let long = RoundArcs.naturalHeight(halfWidth: 400, labelHeight: 13)
        #expect(short == 20)
        #expect(long < 400 / 2)
        #expect(long > short)
    }
}
