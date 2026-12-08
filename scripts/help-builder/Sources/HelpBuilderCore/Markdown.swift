import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// Markdown to HTML with cmark-gfm (tables, strikethrough, autolinks), with hooks to rewrite links and images and to
/// replace fenced code blocks (the UD guidelines' `sdparse` and `conllu` examples become drawn trees).
public struct MarkdownRenderer {
    /// A link's new target, from its target and its text (UD writes `[PROPN]()` and lets its site find the page).
    public var link: (_ url: String, _ text: String) -> String = { url, _ in url }
    public var image: (_ url: String) -> String = { $0 }
    /// Raw HTML for a fenced code block, from its info string and its text; nil keeps the block as code.
    public var codeBlock: (_ info: String, _ code: String) -> String? = { _, _ in nil }
    /// For pages whose links are rewritten in the finished HTML (`HTML.rewriteLinks`), and where the page is on its
    /// own site (for relative images).
    public var linkInHTML: ((_ url: String, _ text: String) -> String)?
    public var sitePath = ""

    public init() {}

    public func render(_ markdown: String) -> String {
        cmark_gfm_core_extensions_ensure_registered()
        // Raw HTML stays: the UD pages carry tables and anchors written in HTML.
        let options = CMARK_OPT_UNSAFE
        guard let parser = cmark_parser_new(options) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in ["table", "strikethrough", "autolink"] {
            if let ext = cmark_find_syntax_extension(name) { cmark_parser_attach_syntax_extension(parser, ext) }
        }
        markdown.withCString { cmark_parser_feed(parser, $0, strlen($0)) }
        guard let document = cmark_parser_finish(parser) else { return "" }
        defer { cmark_node_free(document) }

        var replaced: [(UnsafeMutablePointer<cmark_node>, String)] = []
        let iterator = cmark_iter_new(document)
        while true {
            let event = cmark_iter_next(iterator)
            if event == CMARK_EVENT_DONE { break }
            guard event == CMARK_EVENT_ENTER, let node = cmark_iter_get_node(iterator) else { continue }
            switch cmark_node_get_type(node) {
            case CMARK_NODE_LINK:
                let url = Self.string(cmark_node_get_url(node))
                cmark_node_set_url(node, link(url, Self.plainText(node)))
            case CMARK_NODE_IMAGE:
                cmark_node_set_url(node, image(Self.string(cmark_node_get_url(node))))
            case CMARK_NODE_CODE_BLOCK:
                let info = Self.string(cmark_node_get_fence_info(node)).trimmingCharacters(in: .whitespaces)
                if let html = codeBlock(info, Self.string(cmark_node_get_literal(node))) { replaced.append((node, html)) }
            default:
                break
            }
        }
        cmark_iter_free(iterator)
        for (node, html) in replaced {
            guard let block = cmark_node_new(CMARK_NODE_HTML_BLOCK) else { continue }
            cmark_node_set_literal(block, html.hasSuffix("\n") ? html : html + "\n")
            cmark_node_insert_before(node, block)
            cmark_node_unlink(node)
            cmark_node_free(node)
        }
        guard let html = cmark_render_html(document, options, cmark_parser_get_syntax_extensions(parser)) else { return "" }
        defer { free(html) }
        return String(cString: html)
    }

    private static func string(_ pointer: UnsafePointer<CChar>?) -> String {
        pointer.map { String(cString: $0) } ?? ""
    }

    /// The text of a node's inline children (a link's text).
    private static func plainText(_ node: UnsafeMutablePointer<cmark_node>) -> String {
        var text = ""
        var child = cmark_node_first_child(node)
        while let current = child {
            switch cmark_node_get_type(current) {
            case CMARK_NODE_TEXT, CMARK_NODE_CODE: text += string(cmark_node_get_literal(current))
            default: text += plainText(current)
            }
            child = cmark_node_next(current)
        }
        return text
    }
}

/// Small HTML helpers for the pages the renderer makes.
public enum HTML {
    public static func escape(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(character)
            }
        }
        return out
    }

    /// The text of an HTML fragment: tags dropped, the usual entities read.
    public static func text(of fragment: String) -> String {
        var text = fragment.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "), ("&amp;", "&")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text
    }

    /// GitHub's anchor for a heading, so the wiki's `Page.md#heading` links keep working: lower case, punctuation
    /// dropped (letters, digits, `-` and `_` stay, in any script), spaces to `-`.
    public static func slug(_ heading: String) -> String {
        var slug = ""
        for scalar in heading.lowercased().unicodeScalars {
            if scalar == " " { slug += "-" }
            else if scalar == "-" || scalar == "_" || CharacterSet.alphanumerics.contains(scalar) { slug.unicodeScalars.append(scalar) }
        }
        return slug
    }

    /// Gives every heading an `id` (GitHub's slug, numbered when it repeats), for links within and between pages.
    public static func addHeadingIDs(_ html: String) -> String {
        let regex = try! NSRegularExpression(pattern: "<h([1-6])>(.*?)</h\\1>", options: [.dotMatchesLineSeparators])
        var used: [String: Int] = [:]
        var out = ""
        var last = html.startIndex
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            let range = Range(match.range, in: html)!
            let level = String(html[Range(match.range(at: 1), in: html)!])
            let inner = String(html[Range(match.range(at: 2), in: html)!])
            var id = slug(text(of: inner))
            if let count = used[id] { used[id] = count + 1; id += "-\(count)" } else { used[id] = 1 }
            out += html[last..<range.lowerBound]
            out += "<h\(level) id=\"\(escape(id))\">\(inner)</h\(level)>"
            last = range.upperBound
        }
        out += html[last...]
        return out
    }

    /// Rewrites the target of every `<a href>` (from Markdown or written as HTML) and every `<img src>`.
    public static func rewriteLinks(_ html: String, link: (_ url: String, _ text: String) -> String,
                                    image: (_ url: String) -> String) -> String {
        let anchor = try! NSRegularExpression(pattern: "<a(\\s[^>]*?)?\\shref=\"([^\"]*)\"([^>]*)>(.*?)</a>", options: [.dotMatchesLineSeparators])
        var out = replace(anchor, in: html) { groups in
            let url = groups[2].replacingOccurrences(of: "&amp;", with: "&")
            return "<a\(groups[1]) href=\"\(escape(link(url, text(of: groups[4]))))\"\(groups[3])>\(groups[4])</a>"
        }
        let img = try! NSRegularExpression(pattern: "<img(\\s[^>]*?)?\\ssrc=\"([^\"]*)\"")
        out = replace(img, in: out) { groups in "<img\(groups[1]) src=\"\(escape(image(groups[2])))\"" }
        return out
    }

    /// Replaces each match of `regex` with `transform` of its groups (group 0 the whole match, "" for a group that
    /// didn't take part).
    public static func replace(_ regex: NSRegularExpression, in text: String, _ transform: ([String]) -> String) -> String {
        var out = ""
        var last = text.startIndex
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let range = Range(match.range, in: text)!
            let groups = (0..<match.numberOfRanges).map { index in
                Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
            }
            out += text[last..<range.lowerBound]
            out += transform(groups)
            last = range.upperBound
        }
        out += text[last...]
        return out
    }

    /// The first paragraph's text, shortened: the page's description for Help's search results.
    public static func summary(of html: String, limit: Int = 200) -> String {
        guard let range = html.range(of: "<p>(.*?)</p>", options: .regularExpression) else { return "" }
        let paragraph = text(of: String(html[range])).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard paragraph.count > limit else { return paragraph }
        let cut = paragraph.prefix(limit)
        return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
    }
}

/// A page's YAML front matter (UD's `title:` and `shortdef:`), read as flat `key: value` lines, and the text after it.
public func splitFrontMatter(_ text: String) -> (fields: [String: String], body: String) {
    guard text.hasPrefix("---\n") else { return ([:], text) }
    let rest = text.dropFirst(4)
    guard let end = rest.range(of: "\n---\n") ?? rest.range(of: "\n---", options: .anchored) else { return ([:], text) }
    var fields: [String: String] = [:]
    for line in rest[..<end.lowerBound].split(separator: "\n") {
        guard let colon = line.firstIndex(of: ":") else { continue }
        let key = line[..<colon].trimmingCharacters(in: .whitespaces)
        var value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        if value.count >= 2, let first = value.first, first == "'" || first == "\"", value.last == first {
            value = String(value.dropFirst().dropLast())
        }
        fields[key] = value
    }
    return (fields, String(rest[end.upperBound...]))
}
