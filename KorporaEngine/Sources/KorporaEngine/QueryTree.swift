import Foundation

/// A pando-CQL query's tokens as a tree (docs/trees.md, step 6): the nodes are the query's tokens (`QueryNodes`), the
/// edges its dependency operators between them. Read from the operators between neighbouring tokens, as pando reads a
/// chain (each operator relates the two tokens next to it):
///
/// - `A > B`: B is a child of A; `A < B`: A is a child of B.
/// - `A >> B`: B is a descendant of A; `A << B`: A is a descendant of B.
/// - `A ~ B`: B has the same head as A. When the query says what that head is, anywhere in the chain (`V > A ~ B`,
///   `A ~ B < V`), both hang under it; when it
///   doesn't (`A ~ B`), both hang under an unnamed head (a `head` vertex), which the query asks for without a condition.
/// - `A !> B`, `A !< B` (the head on the arrow's open side, as above): one of the two is left out of the hit, marked
///   `isNegated`; the edge stays head to dependent, negated. Which one, as pando reads it (checked on UD, pando 0.4.11):
///   the dependent ("the head without such a dependent": `[upos="VERB"] !> [deprel="obj"]` gives the verb alone), unless the
///   dependent is tied to another token of the chain by a dependency operator; then the head ("the dependent without such a
///   head": `[upos="VERB"] !> [deprel="obj"] > [deprel="advmod"]` is `[deprel="obj" & not parent [upos="VERB"]] >
///   [deprel="advmod"]`, 3,110 hits with the obj and the advmod; `[upos="VERB"] > [deprel="nsubj"] !< [upos="NOUN"]` is
///   `[upos="VERB"] > [deprel="nsubj" & not parent [upos="NOUN"]]`).
/// - Two tokens with no operator between them (`[...] [...]`, or a gap) are a sequence: no edge.
///
/// A node with two heads in the query (`A > B < C`) keeps both edges; the first is its place in the tree.
public struct QueryTree: Equatable, Sendable {
    public enum Relation: String, Sendable {
        case child, descendant
    }

    /// A node of the tree: a token of the query (`node`, its index in `QueryNodes`) or an unnamed head (`node` nil).
    public struct Vertex: Equatable, Sendable {
        public var node: Int?
        /// Not part of the hit (`!>`, `!<`): drawn struck through.
        public var isNegated = false
    }

    public struct Edge: Equatable, Sendable {
        /// Indices into `vertices`.
        public var head: Int
        public var dependent: Int
        public var relation: Relation
        /// The dependency layer the operator names (`>:deps`), if any.
        public var layer: String?
        /// `!>`, `!<`: the dependent is left out.
        public var isNegated = false
    }

    public let nodes: QueryNodes
    /// The query's tokens first, in query order (vertex `i` is node `i`), then the unnamed heads.
    public private(set) var vertices: [Vertex]
    public private(set) var edges: [Edge] = []

    /// Whether the query has a dependency operator between its tokens: a tree worth drawing.
    public var isDependencyQuery: Bool { !edges.isEmpty }

    /// Each vertex's head in the tree (the first edge into it that isn't negated, else the first), or nil for a root.
    public var heads: [Int?] {
        var heads = [Int?](repeating: nil, count: vertices.count)
        for edge in edges where !edge.isNegated && heads[edge.dependent] == nil { heads[edge.dependent] = edge.head }
        for edge in edges where heads[edge.dependent] == nil { heads[edge.dependent] = edge.head }
        return heads
    }

    /// For a negated edge: whether its head is the node left out (the dependent is asked for without such a head),
    /// rather than its dependent.
    public func leavesOutHead(_ edge: Edge) -> Bool {
        edge.isNegated && vertices[edge.head].isNegated && !vertices[edge.dependent].isNegated
    }

    /// The edge that puts `vertex` in its place (the first into it that isn't negated, else the first).
    public func edge(into vertex: Int) -> Edge? {
        edges.first { $0.dependent == vertex && !$0.isNegated } ?? edges.first { $0.dependent == vertex }
    }

    public init(_ text: String) {
        self.init(QueryNodes(text))
    }

    public init(_ nodes: QueryNodes) {
        self.nodes = nodes
        vertices = nodes.nodes.map { Vertex(node: $0.index) }
        guard nodes.unsupportedReason == nil, nodes.nodes.count >= 2 else { return }
        let ns = nodes.text as NSString
        let tokens = CQLLexer.tokens(in: nodes.text)
        var operators: [(left: Int, symbol: String, right: Int, layer: String?)] = []
        for (left, right) in zip(nodes.nodes, nodes.nodes.dropFirst()) {
            // The operator: the first arrow or `~` at the top level between the two tokens (after a repeat mark).
            let from = left.bracketRange.location + left.bracketRange.length
            let to = right.range.location
            let between = tokens.filter { $0.depth == 0 && $0.range.location >= from && $0.end <= to }
            guard let index = between.firstIndex(where: {
                $0.kind == .arrow || ($0.kind == .other && ns.substring(with: $0.range) == "~")
            }) else { continue }
            let symbol = ns.substring(with: between[index].range)
            // `>:deps`: a layer right after the operator.
            var layer: String?
            if index + 2 < between.count, between[index + 1].kind == .colon,
               between[index + 1].range.location == between[index].end, between[index + 2].kind == .identifier {
                layer = ns.substring(with: between[index + 2].range)
            }
            operators.append((left.index, symbol, right.index, layer))
        }
        // The tokens a dependency operator other than a negated one ties to another token.
        var tied = Set<Int>()
        for item in operators where !item.symbol.hasPrefix("!") {
            tied.insert(item.left)
            tied.insert(item.right)
        }
        // `~` last, so a pair takes the head either of its two gets anywhere in the chain (`A ~ B < V` is `V > A ~ B`).
        for item in operators where item.symbol != "~" {
            relate(item.left, item.symbol, item.right, layer: item.layer, tied: tied)
        }
        // A run (`A ~ B ~ C < V`) passes a head along it: pairs with a known head first, again until none is left; a pair
        // with none anywhere gets an unnamed head, which its neighbours in the run then take.
        var pending = operators.filter { $0.symbol == "~" }.map { ($0.left, $0.right) }
        while let first = pending.first {
            if let index = pending.firstIndex(where: { childHead(of: $0.0) != nil || childHead(of: $0.1) != nil }) {
                sameHead(pending[index].0, pending[index].1)
                pending.remove(at: index)
            } else {
                sameHead(first.0, first.1)
                pending.removeFirst()
            }
        }
    }

    /// The head of `vertex` in the basic tree: the head of the edge into it that is a plain child edge.
    private func childHead(of vertex: Int) -> Int? {
        guard let edge = edge(into: vertex), edge.relation == .child, !edge.isNegated else { return nil }
        return edge.head
    }

    /// `A ~ B`: both under the head either has, or under a head of their own (an unnamed vertex).
    private mutating func sameHead(_ a: Int, _ b: Int) {
        let head: Int
        if let known = childHead(of: a) ?? childHead(of: b) {
            head = known
        } else {
            vertices.append(Vertex(node: nil))
            head = vertices.count - 1
        }
        for vertex in [a, b] where childHead(of: vertex) == nil { add(head: head, dependent: vertex, .child, layer: nil) }
    }

    private mutating func relate(_ a: Int, _ symbol: String, _ b: Int, layer: String?, tied: Set<Int>) {
        switch symbol {
        case ">": add(head: a, dependent: b, .child, layer: layer)
        case "<": add(head: b, dependent: a, .child, layer: layer)
        case ">>": add(head: a, dependent: b, .descendant, layer: layer)
        case "<<": add(head: b, dependent: a, .descendant, layer: layer)
        case "!>":
            vertices[tied.contains(b) ? a : b].isNegated = true
            add(head: a, dependent: b, .child, layer: layer, negated: true)
        case "!<":
            vertices[tied.contains(a) ? b : a].isNegated = true
            add(head: b, dependent: a, .child, layer: layer, negated: true)
        default:
            break
        }
    }

    private mutating func add(head: Int, dependent: Int, _ relation: Relation, layer: String?, negated: Bool = false) {
        // A vertex never heads itself, through any path: an edge that would close a circle is left out.
        var current: Int? = head
        var seen = Set<Int>()
        while let vertex = current, seen.insert(vertex).inserted {
            if vertex == dependent { return }
            current = edge(into: vertex)?.head
        }
        edges.append(Edge(head: head, dependent: dependent, relation: relation, layer: layer, isNegated: negated))
    }

    // MARK: Labels

    /// A token's conditions, shortened for a label: its top-level `&` parts, each without spaces around `=`, `!=`
    /// and a plain quoted value's quotes (`upos="VERB"` is `upos=VERB`); `[]` is "any word". At most `limit` lines, the
    /// last saying how many more there are.
    public func conditions(of node: Int, limit: Int = 3) -> [String] {
        guard nodes.nodes.indices.contains(node) else { return [] }
        let ns = nodes.text as NSString
        let bracket = nodes.nodes[node].bracketRange
        guard bracket.length >= 2 else { return [] }
        let inner = NSRange(location: bracket.location + 1, length: bracket.length - 2)
        let text = ns.substring(with: inner)
        // Split on `&` at the token's own level (depth 1 in the whole text).
        var parts: [String] = []
        var start = inner.location
        for token in CQLLexer.tokens(in: nodes.text) where token.kind == .logic && token.depth == 1
            && token.range.location > inner.location && token.end <= inner.location + inner.length
            && ns.substring(with: token.range) == "&" {
            parts.append(ns.substring(with: NSRange(location: start, length: token.range.location - start)))
            start = token.end
        }
        parts.append(ns.substring(with: NSRange(location: start, length: inner.location + inner.length - start)))
        let lines = parts.map(Self.shortened).filter { !$0.isEmpty }
        if lines.isEmpty { return text.trimmingCharacters(in: .whitespaces).isEmpty ? ["any word"] : [] }
        guard lines.count > limit else { return lines }
        return Array(lines.prefix(limit - 1)) + ["+\(lines.count - limit + 1) more"]
    }

    /// One condition for a label: spaces collapsed, none around a comparison, a plain value without its quotes.
    static func shortened(_ condition: String) -> String {
        var text = condition.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        for op in ["!=", "<=", ">=", "="] {
            text = text.replacingOccurrences(of: " \(op) ", with: op).replacingOccurrences(of: " \(op)", with: op)
                .replacingOccurrences(of: "\(op) ", with: op)
        }
        // `attr="value"` with a plain value (letters, digits, `_`, `-`, `:`): no quotes.
        if let quote = text.firstIndex(of: "\""), text.last == "\"", text.distance(from: quote, to: text.endIndex) >= 2 {
            let value = text[text.index(after: quote)..<text.index(before: text.endIndex)]
            if !value.isEmpty, value.allSatisfy({ $0.isLetter || $0.isNumber || "_-:".contains($0) }),
               !text[..<quote].contains("\"") {
                text = String(text[..<quote]) + value
            }
        }
        return text
    }
}
