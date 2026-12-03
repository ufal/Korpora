import Foundation

/// Where the nodes of a sentence's dependency tree go in the Tree style (docs/trees.md, "What js-treex-view does"): the
/// order-preserving layout of js-treex-view. Each node's row is its depth (the root's row 0); a row is as tall as its
/// tallest node; x walks the words in sentence order and never goes back, a node standing at least `xSkip` right of
/// the one before it and of the last node already in its row. So the sentence still reads left to right across the
/// tree, nodes in one row never overlap, a parent is not centred over its children (the edges slant), and a
/// non-projective tree needs nothing special. Pure: from node sizes and depths to positions, tested without a window.
struct DependencyTreeLayout: Equatable {
    /// The left edge of each node's box.
    var x: [Double]
    /// The top of each node's box (its row's top).
    var y: [Double]
    var widths: [Double]
    /// The top of each row.
    var rowY: [Double]
    var width: Double
    var height: Double

    /// The middle of a node's box, where its dot and edges are.
    func centreX(_ node: Int) -> Double { x[node] + widths[node] / 2 }

    /// `widths`, `heights`: each node's box; `depths`: each node's row; `xSkip`: the least room between two nodes
    /// along the line; `ySkip`: the room between two rows, where the edges run.
    init(widths: [Double], heights: [Double], depths: [Int], xSkip: Double = 10, ySkip: Double = 18) {
        precondition(widths.count == heights.count && widths.count == depths.count, "a size and a depth for every node")
        self.widths = widths
        let rows = (depths.max() ?? -1) + 1
        var rowHeights = [Double](repeating: 0, count: rows)
        for (node, depth) in depths.enumerated() { rowHeights[depth] = max(rowHeights[depth], heights[node]) }
        var top = 0.0
        rowY = rowHeights.map { height in
            defer { top += height + ySkip }
            return top
        }
        height = rows == 0 ? 0 : top - ySkip

        var rightEdge = [Double?](repeating: nil, count: rows)
        var left = -xSkip
        x = []
        for (node, depth) in depths.enumerated() {
            left = max(left + xSkip, (rightEdge[depth] ?? -Double.infinity) + xSkip)
            x.append(left)
            rightEdge[depth] = left + widths[node]
        }
        width = rightEdge.compactMap { $0 }.max() ?? 0
        let rowY = rowY
        y = depths.map { rowY[$0] }
    }
}
