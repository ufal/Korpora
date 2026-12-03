import Foundation

/// A hit's sentences written back as CoNLL-U (docs/trees.md, step 4: the extended context window's Export).
///
/// Each sentence gets its `sent_id` (when the corpus has one) and its `text` (the forms, a space after each but where
/// `misc` says `SpaceAfter=No`), then a line per word: ID, FORM, LEMMA, UPOS, XPOS, FEATS, HEAD, DEPREL, DEPS, MISC, a
/// value the corpus doesn't have as `_`. HEAD is the head's ID, 0 for the root; a tree that is not valid has lost its
/// heads (`SentenceTree.problem`), so its HEADs are `_` and a comment says why.
extension SentenceTree {
    /// The columns after ID and FORM, as the corpus's attributes are named, but HEAD.
    private static let columns = ["lemma", "upos", "xpos", "feats", "head", "deprel", "deps", "misc"]

    /// The sentence in CoNLL-U, its comment lines first, then `comments` (each as `# ` and the line), ending in the
    /// blank line that closes a sentence.
    public func conllu(comments: [String] = []) -> String {
        var lines: [String] = []
        if let sentenceID, !sentenceID.isEmpty { lines.append("# sent_id = \(Self.clean(sentenceID))") }
        lines.append("# text = \(Self.clean(text))")
        if let problemDescription { lines.append("# invalid tree: \(Self.clean(problemDescription))") }
        lines += comments.map { "# " + Self.clean($0) }
        for (index, token) in tokens.enumerated() {
            var row = [String(index + 1), Self.field(token.form)]
            for column in Self.columns {
                if column == "head" {
                    row.append(isValid ? token.head.map { String($0 + 1) } ?? "0" : "_")
                } else {
                    row.append(Self.field(token.attributes[column]))
                }
            }
            lines.append(row.joined(separator: "\t"))
        }
        return lines.joined(separator: "\n") + "\n\n"
    }

    /// Several sentences (a hit across a boundary) as one CoNLL-U file; `comments` go before the first.
    public static func conllu(_ trees: [SentenceTree], comments: [String] = []) -> String {
        trees.enumerated().map { $1.conllu(comments: $0 == 0 ? comments : []) }.joined()
    }

    /// The sentence's text: the forms, joined as `SpaceAfter=No` says.
    public var text: String {
        tokens.enumerated().map { index, token in
            let joined = (token.attributes["misc"] ?? "").split(separator: "|").contains("SpaceAfter=No")
            return token.form + (index == tokens.count - 1 || joined ? "" : " ")
        }.joined()
    }

    /// A column's value: `_` for none, and no tab or line break to break the line.
    private static func field(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "_" }
        return clean(value)
    }

    private static func clean(_ value: String) -> String {
        value.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
}
