import Foundation

/// The dependency tree of one sentence of a hit (docs/trees.md), read from pando's `fragment` option: every token in
/// sentence order with its attributes and the index of its head.
///
/// A tree from a parsed corpus can be broken (a cycle, no root, a head outside the sentence). Such a tree keeps its
/// words and attributes but has `problem` set and no heads, so nothing draws it: a view says why instead (the user,
/// 2026-12-03: an invalid parse needn't be drawn, a message is enough).
public struct SentenceTree: Sendable, Equatable {
    public struct Token: Sendable, Equatable {
        /// The word.
        public var form: String
        /// Every other attribute pando gave (`lemma`, `upos`, `feats`, `deprel`, ...); empty values are left out.
        public var attributes: [String: String]
        /// The index of the head in `tokens`; nil for a root (and for every token of an invalid tree).
        public var head: Int?
        /// Whether the query matched this token (a gap word between matched tokens is not matched).
        public var isMatch: Bool
        /// The query node it matched (`QueryNodes.nodes`), where that can be told.
        public var node: Int?

        public init(form: String, attributes: [String: String] = [:], head: Int? = nil, isMatch: Bool = false,
                    node: Int? = nil) {
            self.form = form
            self.attributes = attributes
            self.head = head
            self.isMatch = isMatch
            self.node = node
        }

        /// The relation to the head (`deprel`), "" when there is none.
        public var relation: String { attributes["deprel"] ?? "" }
    }

    /// Why a tree can't be drawn.
    public enum Problem: Error, Sendable, Equatable {
        /// No token is a root.
        case noRoot
        /// The token at this index is on a cycle of heads.
        case cycle(Int)
        /// The token at this index names a head that isn't in the sentence.
        case headOutside(Int)
    }

    /// The sentence's `id` in the corpus (`s-663065`), where pando gives one.
    public var sentenceID: String?
    public var tokens: [Token]
    /// Why the tree can't be drawn; nil for a valid one.
    public private(set) var problem: Problem?

    /// Checks the heads; an invalid tree keeps its tokens without heads. `unresolvedHead`: a token whose head was
    /// named but isn't in the sentence.
    public init(sentenceID: String? = nil, tokens: [Token], unresolvedHead: Int? = nil) {
        self.sentenceID = sentenceID
        self.tokens = tokens
        problem = unresolvedHead.map(Problem.headOutside) ?? Self.problem(heads: tokens.map(\.head))
        if problem != nil {
            for index in self.tokens.indices { self.tokens[index].head = nil }
        }
    }

    public var isValid: Bool { problem == nil }

    /// What is wrong with `heads` (each an index into the same list, nil for a root): nil when every token reaches a
    /// root. Several roots are allowed (a forest still draws). Never loops: each token is walked once.
    public static func problem(heads: [Int?]) -> Problem? {
        guard !heads.isEmpty else { return nil }
        if let outside = heads.firstIndex(where: { head in head.map { !heads.indices.contains($0) } ?? false }) {
            return .headOutside(outside)
        }
        guard heads.contains(where: { $0 == nil }) else { return .noRoot }
        // 0: not seen, 1: on the path being walked, 2: reaches a root.
        var state = [UInt8](repeating: 0, count: heads.count)
        for start in heads.indices where state[start] == 0 {
            var path: [Int] = []
            var current: Int? = start
            while let index = current, state[index] != 2 {
                if state[index] == 1 { return .cycle(index) }
                state[index] = 1
                path.append(index)
                current = heads[index]
            }
            for index in path { state[index] = 2 }
        }
        return nil
    }

    /// Each token's distance from its root (a root is 0); nil for an invalid tree.
    public var depths: [Int]? {
        guard isValid else { return nil }
        var depths = [Int?](repeating: nil, count: tokens.count)
        for start in tokens.indices where depths[start] == nil {
            var path: [Int] = []
            var current = start
            while depths[current] == nil, let head = tokens[current].head {
                path.append(current)
                current = head
            }
            var depth = depths[current] ?? 0
            if depths[current] == nil { depths[current] = 0 }
            for index in path.reversed() {
                depth += 1
                depths[index] = depth
            }
        }
        return depths.map { $0 ?? 0 }
    }

    /// A sentence for people: why the tree can't be drawn, naming the word.
    public var problemDescription: String? {
        guard let problem else { return nil }
        func word(_ index: Int) -> String {
            tokens.indices.contains(index) ? "\u{201C}\(tokens[index].form)\u{201D} (word \(index + 1))" : "word \(index + 1)"
        }
        switch problem {
        case .noRoot: return "No word of the sentence is its root."
        case .cycle(let index): return "The heads go round in a circle through \(word(index))."
        case .headOutside(let index): return "The head of \(word(index)) is not in the sentence."
        }
    }
}

extension SentenceTree {
    /// The trees of a hit read with `sentence` and `fragment` (pando's query JSON): one for each sentence the hit
    /// touches. `nodeCount`: how many nodes the query has when its listed tokens are its nodes in order
    /// (`PandoConcordance.nodeCount`), else 0.
    ///
    /// Heads are found by id within their own sentence (a corpus's own ids repeat across sentences). The matched
    /// tokens are found by position: the fragment's sentences are contiguous, and the hit's left context is exactly
    /// the words before the match in them, so the match starts at index `left.count` of the fragment.
    static func trees(fromHit hit: [String: Any], nodeCount: Int) -> [SentenceTree] {
        guard let xml = hit["fragment"] as? String, !xml.isEmpty else { return [] }
        let sentences = PandoFragment.sentences(xml)
        let start = hit["match_start"] as? Int ?? 0
        let context = hit["context"] as? [String: Any]
        let leftCount = (context?["left"] as? String ?? "").split(separator: " ").count
        // Fragment index of each matched position, and its node.
        let listed = (hit["tokens"] as? [[String: Any]] ?? []).compactMap { $0["pos"] as? Int }
        let nodesKnown = nodeCount > 0 && listed.count == nodeCount && Set(listed).count == nodeCount
        var matched: [Int: Int?] = [:]
        for (order, position) in listed.enumerated() {
            matched[position - start + leftCount] = nodesKnown ? order : nil
        }

        var trees: [SentenceTree] = []
        var offset = 0
        for sentence in sentences {
            var byID: [String: Int] = [:]
            for (index, token) in sentence.tokens.enumerated() {
                if let id = token["id"], byID[id] == nil { byID[id] = index }
            }
            var unresolved: Int?
            let tokens = sentence.tokens.enumerated().map { index, values -> Token in
                var head: Int?
                if let named = values["head"], !named.isEmpty, named != "0" {
                    head = byID[named]
                    if head == nil, unresolved == nil { unresolved = index }
                }
                var attributes = values
                for key in ["form", "id", "head"] { attributes[key] = nil }
                let match = matched[offset + index]
                return Token(form: values["form"] ?? "", attributes: attributes, head: head, isMatch: match != nil,
                             node: match ?? nil)
            }
            trees.append(SentenceTree(sentenceID: sentence.id, tokens: tokens, unresolvedHead: unresolved))
            offset += sentence.tokens.count
        }
        return trees
    }
}

extension ConcordanceHandle {
    /// For engines that can't give a hit's dependency trees.
    public func sentenceTrees(forViewRow row: Int, attributes: [String]) async throws -> [SentenceTree] {
        throw PandoError.unsupported("Showing the dependency tree of a sentence")
    }
}
