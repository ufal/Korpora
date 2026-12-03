import AppKit
import KorporaEngine

/// A dependency query drawn as a tree (docs/trees.md, step 6; `QueryTree`): each token of the query a node with its badge
/// (its name, in its colour, as in the query and hit strips and the frequency columns) and its conditions under it,
/// shortened (`upos=VERB`); edges from head to dependent, labelled with the relation: `child`, `descendant` (dashed),
/// and for `!>`, `!<` (dashed red, the node left out of the hit struck through) `without` when the dependent is left out
/// or `not its head` when the head is (`QueryTree` says which, as pando reads it). A head the query asks for
/// with no condition of its own (`A ~ B`) is a hollow grey node. Laid out as the sentence trees are
/// (`DependencyTreeLayout`), in query order.
///
/// Shown in the Frequency and Collocation sheets (a click picks a node, as in the strips), in the frequency results
/// (what is counted for each node under it) and under the concordance's query field (as it is typed).
final class QueryTreeView: NSView, NSViewToolTipOwner, TreeDrawing {
    var tree: QueryTree? { didSet { rebuild() } }
    /// Nodes drawn stronger: the anchor of a collocation, the nodes a frequency counts.
    var selectedNodes: Set<Int> = [] { didSet { if selectedNodes != oldValue { needsDisplay = true } } }
    /// A line under a node's conditions, in its colour: what a frequency counts of it (`lemma, upos`).
    var notes: [Int: String] = [:] { didSet { if notes != oldValue { rebuild() } } }
    /// A click on a pickable node, with its box (this view's coordinates, to anchor a popover). Nil: nodes aren't clickable.
    var onPick: ((Int, NSRect) -> Void)? { didSet { window?.invalidateCursorRects(for: self) } }
    /// Told when the tree's size changes (another query, a note added), so a frame around it can follow.
    var onResize: (() -> Void)?

    override var isFlipped: Bool { true }

    private static let margin: CGFloat = 8
    private static let badgeHeight: CGFloat = 16
    private static let badgeFont = NSFont.systemFont(ofSize: 10, weight: .bold)
    private static let conditionFont = NSFont.monospacedSystemFont(ofSize: 10.5, weight: .regular)
    private static let edgeFont = NSFont.systemFont(ofSize: 9.5)
    private static let noteFont = NSFont.systemFont(ofSize: 10.5, weight: .semibold)

    /// Per vertex: its lines under the badge, its box.
    private var lines: [[NSAttributedString]] = []
    private var boxes: [NSRect] = []
    private var contentSize = NSSize.zero
    private var toolTipTexts: [NSView.ToolTipTag: String] = [:]

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: NSSize {
        NSSize(width: contentSize.width + 2 * Self.margin, height: contentSize.height + 2 * Self.margin)
    }

    // MARK: Layout

    private func name(of vertex: Int) -> String {
        guard let tree, let node = tree.vertices[vertex].node else { return "" }
        return tree.nodes.nodes[node].name
    }

    private func badgeWidth(_ vertex: Int) -> CGFloat {
        let text = name(of: vertex) as NSString
        return max(Self.badgeHeight, ceil(text.size(withAttributes: [.font: Self.badgeFont]).width) + 10)
    }

    private func rebuild() {
        let oldSize = contentSize
        defer {
            if contentSize != oldSize { onResize?() }
            invalidateIntrinsicContentSize()
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
            resetToolTips()
        }
        guard let tree, tree.isDependencyQuery else {
            lines = []
            boxes = []
            contentSize = .zero
            setAccessibilityLabel("")
            return
        }
        let condition: [NSAttributedString.Key: Any] = [.font: Self.conditionFont, .foregroundColor: NSColor.secondaryLabelColor]
        lines = tree.vertices.indices.map { vertex in
            guard let node = tree.vertices[vertex].node else {
                return [NSAttributedString(string: "any head", attributes: condition)]
            }
            var result = tree.conditions(of: node).map { NSAttributedString(string: $0, attributes: condition) }
            if let note = notes[node] {
                result.append(NSAttributedString(string: note, attributes: [.font: Self.noteFont,
                                                                            .foregroundColor: NodeColors.color(at: node)]))
            }
            return result
        }
        let widths = tree.vertices.indices.map { vertex in
            Double(max(badgeWidth(vertex), lines[vertex].map { ceil($0.size().width) }.max() ?? 0))
        }
        let heights = lines.map { lines in
            Double(Self.badgeHeight + 3 + lines.map { ceil($0.size().height) }.reduce(0, +))
        }
        // In query order, an unnamed head just before its first dependent (the layout keeps the order it is given).
        var order = tree.vertices.indices.filter { tree.vertices[$0].node != nil }
        for vertex in tree.vertices.indices where tree.vertices[vertex].node == nil {
            let first = tree.edges.filter { $0.head == vertex }.map(\.dependent).min() ?? order.count
            order.insert(vertex, at: order.firstIndex(of: first) ?? order.count)
        }
        let heads = tree.heads
        func depth(_ vertex: Int) -> Int {
            var depth = 0
            var current = heads[vertex]
            while let head = current, depth <= heads.count {
                depth += 1
                current = heads[head]
            }
            return depth
        }
        let layout = DependencyTreeLayout(widths: order.map { widths[$0] }, heights: order.map { heights[$0] },
                                          depths: order.map(depth), xSkip: 22, ySkip: 34)
        boxes = [NSRect](repeating: .zero, count: tree.vertices.count)
        for (position, vertex) in order.enumerated() {
            boxes[vertex] = NSRect(x: Self.margin + CGFloat(layout.x[position]), y: Self.margin + CGFloat(layout.y[position]),
                                   width: CGFloat(widths[vertex]), height: CGFloat(heights[vertex]))
        }
        contentSize = NSSize(width: layout.width, height: layout.height)
        setAccessibilityLabel("Query tree: " + tree.edges.map { edge in
            "\(describe(edge.head)) \(relationName(edge)) \(describe(edge.dependent))"
        }.joined(separator: "; "))
    }

    private func describe(_ vertex: Int) -> String {
        name(of: vertex).isEmpty ? "a head" : "node \(name(of: vertex))"
    }

    private func relationName(_ edge: QueryTree.Edge) -> String {
        // Which end is left out: the dependent ("without" it) or the head ("not its head").
        let negated = (tree?.leavesOutHead(edge) ?? false) ? "not its head" : "without"
        let base = edge.isNegated ? negated : edge.relation.rawValue
        return base + (edge.layer.map { ":\($0)" } ?? "")
    }

    private func badgeRect(_ vertex: Int) -> NSRect {
        let box = boxes[vertex]
        let width = badgeWidth(vertex)
        return NSRect(x: box.midX - width / 2, y: box.minY, width: width, height: Self.badgeHeight)
    }

    /// Where a node is (its box: the badge and the lines under it), for tests and popovers.
    func rect(ofNode node: Int) -> NSRect? {
        guard let tree, let vertex = tree.vertices.firstIndex(where: { $0.node == node }), boxes.indices.contains(vertex) else {
            return nil
        }
        return boxes[vertex]
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        render(on: AppKitTreeCanvas())
    }

    func render(on canvas: TreeCanvas) {
        guard let tree, !boxes.isEmpty else { return }
        // The edges first, under the badges: from below the head's lines to the dependent's badge, each with its
        // relation in a gap past halfway (edges from one head part there, so their labels don't meet).
        for edge in tree.edges {
            let to = badgeRect(edge.dependent)
            let start = NSPoint(x: boxes[edge.head].midX, y: boxes[edge.head].maxY + 3), end = NSPoint(x: to.midX, y: to.minY)
            let path = NSBezierPath()
            path.move(to: start)
            path.line(to: end)
            if edge.relation == .descendant || edge.isNegated { path.setLineDash([4, 3], count: 2, phase: 0) }
            let colour = edge.isNegated ? NSColor.systemRed : NSColor.tertiaryLabelColor
            let label = NSAttributedString(string: relationName(edge), attributes: [
                .font: Self.edgeFont, .foregroundColor: edge.isNegated ? NSColor.systemRed : NSColor.secondaryLabelColor,
            ])
            let size = label.size()
            let along: CGFloat = 0.6
            let middle = NSPoint(x: start.x + (end.x - start.x) * along, y: start.y + (end.y - start.y) * along)
            let labelRect = NSRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width,
                                   height: size.height)
            canvas.stroke(path, colour: colour, width: 1.2, outside: labelRect.insetBy(dx: -2, dy: 0))
            canvas.draw(label, at: labelRect.origin)
        }
        for vertex in tree.vertices.indices {
            let badge = badgeRect(vertex)
            let pill = NSBezierPath(roundedRect: badge, xRadius: badge.height / 2, yRadius: badge.height / 2)
            if let node = tree.vertices[vertex].node {
                let colour = NodeColors.color(at: node)
                let negated = tree.vertices[vertex].isNegated
                if selectedNodes.contains(node) {
                    let ring = badge.insetBy(dx: -3, dy: -3)
                    canvas.stroke(NSBezierPath(roundedRect: ring, xRadius: ring.height / 2, yRadius: ring.height / 2),
                                  colour: colour, width: 2)
                }
                // Left out of the hit: an outline, its name in its colour, struck through.
                if negated {
                    canvas.fill(pill, colour: .textBackgroundColor)
                    canvas.stroke(pill, colour: colour, width: 1.5)
                } else {
                    canvas.fill(pill, colour: colour)
                }
                let text = NSAttributedString(string: name(of: vertex), attributes: [
                    .font: Self.badgeFont, .foregroundColor: negated ? colour : NSColor.white,
                ])
                let size = text.size()
                canvas.draw(text, at: NSPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2))
                if negated {
                    let strike = NSBezierPath()
                    strike.move(to: NSPoint(x: badge.minX + 2, y: badge.maxY - 2))
                    strike.line(to: NSPoint(x: badge.maxX - 2, y: badge.minY + 2))
                    canvas.stroke(strike, colour: .systemRed, width: 1.5)
                }
            } else {
                // A head the query asks for with no condition of its own.
                canvas.stroke(pill, colour: .tertiaryLabelColor, width: 1.2)
            }
            var y = badge.maxY + 3
            for line in lines[vertex] {
                let size = line.size()
                canvas.draw(line, at: NSPoint(x: boxes[vertex].midX - size.width / 2, y: y))
                y += ceil(size.height)
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    // MARK: Clicks, cursor, tooltips

    /// The pickable node at `point`: a token of the query that is one word, always there (`QueryNode.isPickable`), not
    /// left out of the hit.
    func pickableNode(at point: NSPoint) -> Int? {
        guard let tree else { return nil }
        for (vertex, box) in boxes.enumerated() where box.insetBy(dx: -2, dy: -2).contains(point) {
            guard let node = tree.vertices[vertex].node, !tree.vertices[vertex].isNegated,
                  tree.nodes.nodes[node].isPickable else { return nil }
            return node
        }
        return nil
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let onPick, let node = pickableNode(at: point), let box = rect(ofNode: node) else {
            return super.mouseDown(with: event)
        }
        onPick(node, box)
    }

    override func resetCursorRects() {
        guard onPick != nil, let tree else { return }
        for (vertex, box) in boxes.enumerated() {
            guard let node = tree.vertices[vertex].node, pickableNode(at: NSPoint(x: box.midX, y: box.midY)) == node else {
                continue
            }
            addCursorRect(box, cursor: .pointingHand)
        }
    }

    private func resetToolTips() {
        removeAllToolTips()
        toolTipTexts = [:]
        guard let tree else { return }
        let text = tree.nodes.text as NSString
        for (vertex, box) in boxes.enumerated() {
            var tip: String
            if let node = tree.vertices[vertex].node {
                let token = tree.nodes.nodes[node]
                tip = "Node \(token.name): \(text.substring(with: token.bracketRange))"
                if tree.vertices[vertex].isNegated {
                    let outHead = tree.edges.contains { $0.head == vertex && tree.leavesOutHead($0) }
                    tip += outHead
                        ? "\nLeft out of the hit: the query asks for its dependent with a head other than this."
                        : "\nLeft out of the hit: the query asks for its head without such a dependent."
                }
                if !token.isPickable { tip += "\nIt can match several words or none, so it can\u{2019}t be chosen." }
                else if onPick != nil, !tree.vertices[vertex].isNegated { tip += "\nClick to choose it." }
            } else {
                tip = "The head these nodes share (~): any word."
            }
            toolTipTexts[addToolTip(box, owner: self, userData: nil)] = tip
        }
    }

    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint,
              userData data: UnsafeMutableRawPointer?) -> String {
        toolTipTexts[tag] ?? ""
    }
}
