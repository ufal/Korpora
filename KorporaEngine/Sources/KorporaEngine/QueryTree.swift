import Foundation

/// A pando-CQL query's tokens as a tree (docs/trees.md, step 6): the nodes are the query's tokens (`QueryNodes`), the
/// edges its dependency operators between them. Read from the operators between neighbouring tokens, as pando reads a
/// chain (each operator relates the two tokens next to it):
///
/// - `A > B`: B is a child of A; `A < B`: A is a child of B.
/// - `A >> B`: B is a descendant of A; `A << B`: A is a descendant of B.
/// - `A ~ B`: B has the same head as A. When the query says what that head is (`V > A ~ B`), B hangs under it; when it
///   doesn't (`A ~ B`), both hang under an unnamed head (a `head` vertex), which the query asks for without a condition.
/// - `A !> B`: A without such a child B; `A !< B`: B without such a child A. The node left out is not part of the hit:
///   it hangs under the other one, marked `isNegated` (checked on pando: `[upos="VERB"] !> [deprel="obj"]` gives one
///   token per hit, the verb).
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

    /// Each vertex's head in the tree (the first edge into it), or nil for a root.
    public var heads: [Int?] {
        var heads = [Int?](repeating: nil, count: vertices.count)
        for edge in edges where heads[edge.dependent] == nil { heads[edge.dependent] = edge.head }
        return heads
    }

    /// The edge that puts `vertex` in its place (the first into it).
    public func edge(into vertex: Int) -> Edge? { edges.first { $0.dependent == vertex } }

    public init(_ text: String) {
        self.init(QueryNodes(text))
    }

    public init(_ nodes: QueryNodes) {
        self.nodes = nodes
        vertices = nodes.nodes.map { Vertex(node: $0.index) }
        guard nodes.unsupportedReason == nil, nodes.nodes.count >= 2 else { return }
        let ns = nodes.text as NSString
        let tokens = CQLLexer.tokens(in: nodes.text)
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
            relate(left.index, symbol, right.index, layer: layer)
        }
    }

    private mutating func relate(_ a: Int, _ symbol: String, _ b: Int, layer: String?) {
        switch symbol {
        case ">": add(head: a, dependent: b, .child, layer: layer)
        case "<": add(head: b, dependent: a, .child, layer: layer)
        case ">>": add(head: a, dependent: b, .descendant, layer: layer)
        case "<<": add(head: b, dependent: a, .descendant, layer: layer)
        case "!>":
            vertices[b].isNegated = true
            add(head: a, dependent: b, .child, layer: layer, negated: true)
        case "!<":
            vertices[a].isNegated = true
            add(head: b, dependent: a, .child, layer: layer, negated: true)
        case "~":
            // Under A's head, or under a head of their own.
            let head: Int
            if let existing = edge(into: a), existing.relation == .child, !existing.isNegated {
                head = existing.head
            } else {
                vertices.append(Vertex(node: nil))
                head = vertices.count - 1
                add(head: head, dependent: a, .child, layer: nil)
            }
            add(head: head, dependent: b, .child, layer: nil)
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
