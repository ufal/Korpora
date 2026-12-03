import Foundation

/// A hit's context as pando's `fragment` option gives it (docs/concordance-nodes.md, "context attributes"):
/// TEITOK-style XML, `<s id="s-2"><tok id="w-21" lemma="librarian" upos="NOUN" head="w-25">librarian</tok> ...</s>`,
/// one `tok` per corpus position from the first token of the left context to the last of the right one, in order.
///
/// What pando writes (`build_fragment` in its `query_json.cpp`): the word (`form`) is the element's text, never an
/// attribute; every other asked-for positional attribute is an XML attribute, left out when its value is empty or "_";
/// `id` is the corpus's own `id` attribute when it has one, else `w-<position + 1>` - so tokens are matched to
/// positions by their order, not their id; `head` (a token id) is there whenever the corpus has dependencies.
/// Values are escaped as `&amp; &lt; &gt; &quot;`.
enum PandoFragment {
    /// The tokens of `xml` in order, each with its attributes and its word as "form". Empty when there are none.
    static func tokens(_ xml: String) -> [[String: String]] {
        var result: [[String: String]] = []
        let bytes = Array(xml.utf8)
        let open = Array("<tok".utf8), close = Array("</tok>".utf8)
        var index = 0
        func matches(_ pattern: [UInt8], at position: Int) -> Bool {
            position + pattern.count <= bytes.count && bytes[position..<position + pattern.count].elementsEqual(pattern)
        }
        while index < bytes.count {
            guard matches(open, at: index),
                  index + open.count < bytes.count,
                  bytes[index + open.count] == UInt8(ascii: " ") || bytes[index + open.count] == UInt8(ascii: ">") else {
                index += 1
                continue
            }
            index += open.count
            var token: [String: String] = [:]
            // Attributes: name="value" pairs up to '>'.
            while index < bytes.count, bytes[index] != UInt8(ascii: ">") {
                if bytes[index] == UInt8(ascii: " ") { index += 1; continue }
                let nameStart = index
                while index < bytes.count, bytes[index] != UInt8(ascii: "="), bytes[index] != UInt8(ascii: ">") { index += 1 }
                guard index + 1 < bytes.count, bytes[index] == UInt8(ascii: "="), bytes[index + 1] == UInt8(ascii: "\"") else {
                    break
                }
                let name = String(decoding: bytes[nameStart..<index], as: UTF8.self)
                index += 2
                let valueStart = index
                while index < bytes.count, bytes[index] != UInt8(ascii: "\"") { index += 1 }
                token[name] = unescape(String(decoding: bytes[valueStart..<min(index, bytes.count)], as: UTF8.self))
                index += 1
            }
            index += 1
            let textStart = min(index, bytes.count)
            while index < bytes.count, !matches(close, at: index) { index += 1 }
            token["form"] = unescape(String(decoding: bytes[textStart..<min(index, bytes.count)], as: UTF8.self))
            index += close.count
            result.append(token)
        }
        return result
    }

    /// The sentences of `xml` (each `<s>` element, `sentence` on) with their `id` and tokens in order. Tokens
    /// outside any `<s>` make one sentence of their own, so nothing is lost.
    static func sentences(_ xml: String) -> [(id: String?, tokens: [[String: String]])] {
        var result: [(id: String?, tokens: [[String: String]])] = []
        var rest = Substring(xml)
        while let open = rest.range(of: "<s") {
            let after = rest[open.upperBound...]
            // `<s ` or `<s>`: not `<sub` or the like.
            guard let next = after.first, next == " " || next == ">" else {
                rest = after
                continue
            }
            let loose = rest[..<open.lowerBound]
            if loose.contains("<tok") { result.append((nil, tokens(String(loose)))) }
            guard let tagEnd = after.firstIndex(of: ">") else { break }
            let tag = after[..<tagEnd]
            var id: String?
            if let idStart = tag.range(of: "id=\""), let idEnd = tag[idStart.upperBound...].firstIndex(of: "\"") {
                id = unescape(String(tag[idStart.upperBound..<idEnd]))
            }
            let body = after[after.index(after: tagEnd)...]
            let close = body.range(of: "</s>")
            result.append((id, tokens(String(body[..<(close?.lowerBound ?? body.endIndex)]))))
            rest = close.map { body[$0.upperBound...] } ?? Substring()
        }
        if rest.contains("<tok") { result.append((nil, tokens(String(rest)))) }
        return result
    }

    private static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// The attributes of a hit's left and right context words from its fragment, each list aligned with `left` and
    /// `right` (the words of pando's `context`). nil when the hit has no fragment or it doesn't line up with them.
    static func context(of hit: [String: Any], left: [String], right: [String])
        -> (left: [[String: String]], right: [[String: String]])? {
        guard let xml = hit["fragment"] as? String, !xml.isEmpty else { return nil }
        let start = hit["match_start"] as? Int ?? 0
        let end = hit["match_end"] as? Int ?? start
        let matchLength = max(end - start, 0) + 1
        let tokens = tokens(xml)
        guard tokens.count == left.count + matchLength + right.count else { return nil }
        let before = Array(tokens.prefix(left.count))
        let after = Array(tokens.suffix(right.count))
        // The words must be the same ones, or the attributes would land on the wrong words.
        guard before.map({ $0["form"] ?? "" }) == left, after.map({ $0["form"] ?? "" }) == right else { return nil }
        return (before, after)
    }
}
