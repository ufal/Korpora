import Foundation

/// Where the words and arcs of a sentence's dependency arcs go (docs/trees.md, the arcs style as in `tikz-dependency`):
/// the words on one line in sentence order, an arc above them from each head to its dependent, a longer arc above the
/// shorter ones it spans, and the root marked by an arrow from above. Pure: from word widths and heads to positions, so
/// it is tested without a window; the view scales `level` to points and draws.
///
/// An arc's **level** is 1 + the highest level of the arcs already placed whose spans overlap its own by more than a
/// shared end, taking the arcs from the shortest span up. So nested arcs nest, two arcs that meet at a word sit side by
/// side, and arcs that cross (a non-projective tree) get different heights. Where several arcs meet at a word their
/// ends are spread over the word, the arcs to the left on its left half and those to the right on its right half, the
/// longer ones nearer the middle, so they don't start in one point and a higher arc doesn't cross a lower one's top.
struct DependencyArcsLayout: Equatable {
    struct Arc: Equatable {
        var dependent: Int
        var head: Int
        /// 1 for the lowest.
        var level: Int
        /// Where the arc leaves its head and reaches its dependent, along the line.
        var headX: Double
        var dependentX: Double

        var left: Int { min(dependent, head) }
        var right: Int { max(dependent, head) }
    }

    /// The left edge of each word.
    var wordX: [Double]
    var widths: [Double]
    var arcs: [Arc]
    /// The roots (no head), each with the x of its arrow.
    var roots: [(index: Int, x: Double)]
    /// The highest arc's level (0 without arcs); the root arrows come from one level above.
    var maxLevel: Int
    var width: Double

    static func == (a: DependencyArcsLayout, b: DependencyArcsLayout) -> Bool {
        a.wordX == b.wordX && a.widths == b.widths && a.arcs == b.arcs && a.maxLevel == b.maxLevel && a.width == b.width
            && a.roots.map(\.index) == b.roots.map(\.index) && a.roots.map(\.x) == b.roots.map(\.x)
    }

    /// `widths`: each word's width; `heads`: each word's head (an index into the same list), nil for a root; `gap`: the
    /// space between words, or `gaps[i]` after word `i` where given (wider where a label needs the room);
    /// `anchorSpacing`: the most room between two arc ends on one word.
    init(widths: [Double], heads: [Int?], gap: Double = 12, gaps: [Double] = [], anchorSpacing: Double = 6) {
        precondition(widths.count == heads.count, "a head for every word")
        self.widths = widths
        var x = 0.0
        wordX = widths.enumerated().map { index, width in
            defer { x += width + (gaps.indices.contains(index) ? gaps[index] : gap) }
            return x
        }
        width = widths.isEmpty ? 0 : wordX[widths.count - 1] + widths[widths.count - 1]

        // Levels, shortest spans first.
        var arcs: [Arc] = heads.enumerated().compactMap { dependent, head in
            guard let head, head != dependent, widths.indices.contains(head) else { return nil }
            return Arc(dependent: dependent, head: head, level: 0, headX: 0, dependentX: 0)
        }
        arcs.sort { ($0.right - $0.left, $0.left) < ($1.right - $1.left, $1.left) }
        for index in arcs.indices {
            let arc = arcs[index]
            var level = 1
            for placed in arcs[..<index] where max(placed.left, arc.left) < min(placed.right, arc.right) {
                level = max(level, placed.level + 1)
            }
            arcs[index].level = level
        }
        maxLevel = arcs.map(\.level).max() ?? 0

        // Arc ends on each word: to the left (on the word's left half, the farthest outermost) and to the right.
        var ends: [[(arc: Int, isHead: Bool, other: Int)]] = Array(repeating: [], count: widths.count)
        for (index, arc) in arcs.enumerated() {
            ends[arc.head].append((index, true, arc.dependent))
            ends[arc.dependent].append((index, false, arc.head))
        }
        let rootIndices = heads.indices.filter { heads[$0] == nil }
        let wordX = wordX
        for word in widths.indices {
            let centre = wordX[word] + widths[word] / 2
            let half = widths[word] / 2
            let leftward = ends[word].filter { $0.other < word }.sorted { $0.other < $1.other }
            let rightward = ends[word].filter { $0.other > word }.sorted { $0.other < $1.other }
            // A root's arrow takes the centre; the ends keep clear of it.
            let reserved = rootIndices.contains(word) ? 1.0 : 0.0
            func place(_ list: [(arc: Int, isHead: Bool, other: Int)], towardsLeft: Bool) {
                guard !list.isEmpty else { return }
                let step = min(anchorSpacing, half / (Double(list.count) + reserved + 0.5))
                for (rank, end) in list.enumerated() {
                    // From the centre outwards, the farthest word's arc first: a longer arc, which is higher, stands
                    // nearer the centre, so it rises clear of the shorter arcs' tops (outside, it would cross them).
                    let fromCentre = towardsLeft ? Double(rank) + reserved : Double(list.count - rank) - 1 + reserved
                    let offset = fromCentre * step + (reserved == 0 && list.count == 1 ? 0 : step / 2)
                    let x = towardsLeft ? centre - offset : centre + offset
                    if end.isHead { arcs[end.arc].headX = x } else { arcs[end.arc].dependentX = x }
                }
            }
            place(leftward, towardsLeft: true)
            place(rightward, towardsLeft: false)
        }
        self.arcs = arcs
        roots = rootIndices.map { ($0, wordX[$0] + widths[$0] / 2) }
    }
}
