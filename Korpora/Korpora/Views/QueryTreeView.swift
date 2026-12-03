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
    /// The width there is for the tree (its scroll view's, followed by itself): a narrower tree is spread out to it, its
    /// nodes' distances stretched up to `maximumStretch` times, so the query takes the room across rather than down.
    var fittingWidth: CGFloat = 0 {
        didSet {
            guard abs(fittingWidth - oldValue) >= 1 else { return }
            rebuild()
            setFrameSize(intrinsicContentSize)
        }
    }
    static let maximumStretch: CGFloat = 2
    private var clipObserver: NSObjectProtocol?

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
                                          depths: order.map(depth), xSkip: 22, ySkip: 18)
        // Wide and flat: the nodes' centres moved apart to fill the width there is (no more than `maximumStretch`).
        let centres = order.indices.map { CGFloat(layout.x[$0]) + CGFloat(layout.widths[$0]) / 2 }
        let halves = order.indices.map { CGFloat(layout.widths[$0]) / 2 }
        func extent(_ k: CGFloat) -> (left: CGFloat, width: CGFloat) {
            let left = zip(centres, halves).map { $0 * k - $1 }.min() ?? 0
            let right = zip(centres, halves).map { $0 * k + $1 }.max() ?? 0
            return (left, right - left)
        }
        let target = fittingWidth - 2 * Self.margin - 2
        var stretch: CGFloat = 1
        if target > CGFloat(layout.width) {
            var low: CGFloat = 1, high = Self.maximumStretch
            if extent(high).width <= target { low = high }
            for _ in 0..<30 where high - low > 0.001 {
                let middle = (low + high) / 2
                if extent(middle).width <= target { low = middle } else { high = middle }
            }
            stretch = low
        }
        let (left, width) = extent(stretch)
        boxes = [NSRect](repeating: .zero, count: tree.vertices.count)
        for (position, vertex) in order.enumerated() {
            boxes[vertex] = NSRect(x: Self.margin + centres[position] * stretch - halves[position] - left,
                                   y: Self.margin + CGFloat(layout.y[position]),
                                   width: CGFloat(widths[vertex]), height: CGFloat(heights[vertex]))
        }
        contentSize = NSSize(width: ceil(width), height: layout.height)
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
        // The edges first, under the badges and the lines' boxes: from the head's badge centre to the dependent's (as in
        // the sentence trees: an edge leaves the head's text box pointing at the head), each with its relation in a gap
        // past halfway along the part that shows (edges from one head part there, so their labels don't meet). The labels
        // are drawn last, over the boxes.
        var labels: [(NSAttributedString, NSPoint)] = []
        for edge in tree.edges {
            let from = badgeRect(edge.head), to = badgeRect(edge.dependent)
            let (start, end) = Self.visibleSegment(from: NSPoint(x: from.midX, y: from.midY),
                                                   to: NSPoint(x: to.midX, y: to.midY),
                                                   below: -.greatestFiniteMagnitude, radius: to.height / 2)
            let path = NSBezierPath()
            path.move(to: start)
            path.line(to: end)
            if edge.relation == .descendant || edge.isNegated { path.setLineDash([4, 3], count: 2, phase: 0) }
            let colour = edge.isNegated ? NSColor.systemRed : NSColor.tertiaryLabelColor
            let label = NSAttributedString(string: relationName(edge), attributes: [
                .font: Self.edgeFont, .foregroundColor: edge.isNegated ? NSColor.systemRed : NSColor.secondaryLabelColor,
            ])
            let size = label.size()
            // Where the edge leaves the head's lines (their box), on to its end.
            let shown = Self.exit(from: start, towards: end, box: textBox(edge.head))
            let along: CGFloat = 0.55
            let middle = NSPoint(x: shown.x + (end.x - shown.x) * along, y: shown.y + (end.y - shown.y) * along)
            let labelRect = NSRect(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width,
                                   height: size.height)
            canvas.stroke(path, colour: colour, width: 1.2, outside: labelRect.insetBy(dx: -2, dy: 0))
            labels.append((label, labelRect.origin))
        }
        defer { for (label, origin) in labels { canvas.draw(label, at: origin) } }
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
            // The lines on a box, as the sentence tree's labels: an edge passing under them stops at its edge.
            if let text = textBox(vertex) {
                canvas.fill(NSBezierPath(rect: text), colour: NSColor.textBackgroundColor.withAlphaComponent(0.9))
            }
            for line in lines[vertex] {
                let size = line.size()
                canvas.draw(line, at: NSPoint(x: boxes[vertex].midX - size.width / 2, y: y))
                y += ceil(size.height)
            }
        }
    }

    /// The box under a vertex's lines (its conditions and note), nil without lines.
    private func textBox(_ vertex: Int) -> NSRect? {
        guard !lines[vertex].isEmpty else { return nil }
        let top = badgeRect(vertex).maxY + 2
        return NSRect(x: boxes[vertex].minX - 1, y: top, width: boxes[vertex].width + 2, height: boxes[vertex].maxY - top + 1)
    }

    /// Where the line from `start` towards `end` leaves `box` (`start` when it is not in it).
    static func exit(from start: NSPoint, towards end: NSPoint, box: NSRect?) -> NSPoint {
        guard let box else { return start }
        let dx = end.x - start.x, dy = end.y - start.y
        var t: CGFloat = 0
        // The last point along the line that is still in the box.
        for step in stride(from: CGFloat(0), through: 1, by: 0.01) {
            let point = NSPoint(x: start.x + dx * step, y: start.y + dy * step)
            if box.contains(point) { t = step }
        }
        return NSPoint(x: start.x + dx * t, y: start.y + dy * t)
    }

    /// The part of the line from `head` to `dependent` (badge centres) that is shown: from where it passes `below` (under
    /// the head's lines; the head's centre when the dependent is no lower) to `radius` short of the dependent's centre.
    static func visibleSegment(from head: NSPoint, to dependent: NSPoint, below: CGFloat,
                               radius: CGFloat) -> (NSPoint, NSPoint) {
        let dx = dependent.x - head.x, dy = dependent.y - head.y
        let length = max((dx * dx + dy * dy).squareRoot(), 0.001)
        let end = NSPoint(x: dependent.x - dx / length * radius, y: dependent.y - dy / length * radius)
        guard dy > 0, below > head.y, below < end.y else { return (head, end) }
        let t = (below - head.y) / dy
        return (NSPoint(x: head.x + dx * t, y: below), end)
    }

    /// In a scroll view: the tree follows its width (`fittingWidth`).
    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        if let clipObserver { NotificationCenter.default.removeObserver(clipObserver) }
        clipObserver = nil
        guard let clip = superview as? NSClipView else { return }
        clip.postsFrameChangedNotifications = true
        clipObserver = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.fittingWidth = clip.bounds.width }
        }
        fittingWidth = clip.bounds.width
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
