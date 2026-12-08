import CoreText
import Foundation

/// A sentence of the UD guidelines' examples, to be drawn as dependency arcs (as Korpora's Arcs view draws them).
public struct ArcSentence: Equatable {
    public struct Token: Equatable {
        public var form: String
        public var tag: String?
        /// The word's glosses, from the gloss lines that have a word for every word (brat aligns them so):
        /// a transliteration, a word-by-word translation.
        public var glosses: [String] = []
    }

    public struct Arc: Equatable {
        /// nil: the root (an arrow from above).
        public var head: Int?
        public var dependent: Int
        public var label: String
    }

    public var tokens: [Token] = []
    public var arcs: [Arc] = []
    /// A gloss or translation under the sentence (sdparse's `\n` in the word line, a CoNLL-U `# text_en` comment).
    public var gloss: String?
}

/// The two notations of examples in the UD guidelines.
public enum ArcNotation {
    /// brat's `sdparse`: the words on the first line (`word/TAG` gives a tag), then `rel(head, dependent)` lines, a word
    /// written `word-N` when it occurs more than once, `ROOT` as the head of the root. A blank line starts another
    /// sentence. Returns nil when a line can't be read: the example then stays as text.
    public static func sdparse(_ text: String) -> [ArcSentence]? {
        var sentences: [ArcSentence] = []
        var current: ArcSentence?
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") {
                // A blank line between the words and their relations is allowed; after relations it ends the sentence.
                if line.isEmpty, let sentence = current, !sentence.arcs.isEmpty { sentences.append(sentence); current = nil }
                continue
            }
            if current == nil {
                var sentence = ArcSentence()
                // `words \n gloss \n gloss`: a gloss line with one word per word goes under the words (and the relations
                // may name its words); another is a free translation under the sentence.
                let lines = line.components(separatedBy: "\\n").map { $0.trimmingCharacters(in: .whitespaces) }
                sentence.tokens = lines[0].split(separator: " ").map { token($0) }
                var free: [String] = []
                for gloss in lines.dropFirst() where !gloss.isEmpty {
                    let words = gloss.split(separator: " ").map(String.init)
                    if words.count == sentence.tokens.count {
                        for index in words.indices { sentence.tokens[index].glosses.append(words[index]) }
                    } else {
                        free.append(gloss)
                    }
                }
                if !free.isEmpty { sentence.gloss = free.joined(separator: " / ") }
                current = sentence
                continue
            }
            guard let arc = relation(line, in: current!.tokens) else { return nil }
            // brat repeats the relations for each gloss line (`nummod(学生, 三)`, `nummod(student, three)`): once here.
            if !current!.arcs.contains(arc) { current!.arcs.append(arc) }
        }
        if let sentence = current { sentences.append(sentence) }
        return sentences.isEmpty || sentences.contains(where: { $0.tokens.isEmpty }) ? nil : sentences
    }

    /// CoNLL-U, columns split on runs of white space; multiword-token lines and empty nodes are left out, a
    /// `# text_en` comment is the gloss.
    public static func conllu(_ text: String) -> [ArcSentence]? {
        var sentences: [ArcSentence] = []
        var current = ArcSentence()
        var ids: [String: Int] = [:]
        var pending: [(head: String, dependent: Int, label: String)] = []
        func finish() -> Bool {
            guard !current.tokens.isEmpty else { return true }
            for item in pending {
                if item.head == "0" { current.arcs.append(.init(head: nil, dependent: item.dependent, label: item.label)); continue }
                guard let head = ids[item.head] else { return false }
                current.arcs.append(.init(head: head, dependent: item.dependent, label: item.label))
            }
            sentences.append(current)
            current = ArcSentence(); ids = [:]; pending = []
            return true
        }
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { guard finish() else { return nil }; continue }
            if line.hasPrefix("#") {
                // `# text_en = …`, or a free comment before the words (the docs' "# I wrote the letter with a quill."),
                // is the gloss; `# sent_id`, `# text` and the like are not.
                let comment = line.drop(while: { $0 == "#" || $0 == " " })
                if comment.hasPrefix("text_en") {
                    current.gloss = comment.split(separator: "=", maxSplits: 1).last.map { $0.trimmingCharacters(in: .whitespaces) }
                } else if current.tokens.isEmpty, current.gloss == nil, !comment.contains("=") {
                    current.gloss = String(comment)
                }
                continue
            }
            let columns = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard columns.count >= 8 else { return nil }
            if columns[0].contains("-") || columns[0].contains(".") { continue }
            ids[columns[0]] = current.tokens.count
            current.tokens.append(.init(form: columns[1], tag: columns[3] == "_" ? nil : columns[3]))
            if columns[6] != "_" { pending.append((columns[6], current.tokens.count - 1, columns[7])) }
        }
        guard finish(), !sentences.isEmpty else { return nil }
        return sentences
    }

    private static func token(_ text: Substring) -> ArcSentence.Token {
        // `apples/NOUN`, `Mydoc/X[ExtPos=PROPN]`, `because/[ExtPos=ADP]`, `(Nik)/Case=Erg`, `(/PUNCT`: the tag is after
        // the last `/` followed by a capital letter or `[`, with a word before it. `a\\/k\\/a` is the word a/k/a.
        let placeholder = "\u{1}"
        let text = text.replacingOccurrences(of: "\\/", with: placeholder)
        func unescape(_ part: Substring) -> String { part.replacingOccurrences(of: placeholder, with: "/") }
        if let slash = text.lastIndex(of: "/"), slash != text.startIndex {
            let tag = text[text.index(after: slash)...]
            if let first = tag.first, first.isUppercase || first == "[" {
                return .init(form: unescape(text[..<slash]), tag: unescape(tag))
            }
        }
        return .init(form: unescape(text[...]), tag: nil)
    }

    private static func relation(_ line: String, in tokens: [ArcSentence.Token]) -> ArcSentence.Arc? {
        guard let open = line.firstIndex(of: "("), line.hasSuffix(")") else { return nil }
        let label = line[..<open].trimmingCharacters(in: .whitespaces)
        let inside = line[line.index(after: open)..<line.index(before: line.endIndex)]
        // `punct(CNN, ))` and `discourse(Argentina-4, :)-5)`: split on the first ", ".
        let separator = inside.range(of: ", ") ?? inside.range(of: ",")
        guard !label.isEmpty, let separator else { return nil }
        let headText = inside[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
        let dependentText = inside[separator.upperBound...].trimmingCharacters(in: .whitespaces)
        guard let dependent = find(dependentText, in: tokens) else { return nil }
        if headText == "ROOT" || headText.lowercased() == "root-0" { return .init(head: nil, dependent: dependent, label: label) }
        guard let head = find(headText, in: tokens) else { return nil }
        return .init(head: head, dependent: dependent, label: label)
    }

    private static func find(_ word: String, in tokens: [ArcSentence.Token]) -> Int? {
        if let dash = word.lastIndex(of: "-"), let number = Int(word[word.index(after: dash)...]),
           number >= 1, number <= tokens.count {
            let bare = String(word[..<dash])
            if tokens[number - 1].form == bare || tokens[number - 1].glosses.contains(bare) { return number - 1 }
        }
        let lower = word.lowercased()
        return tokens.firstIndex(where: { $0.form == word }) ?? tokens.firstIndex(where: { $0.glosses.contains(word) })
            ?? tokens.firstIndex(where: { $0.form.lowercased() == lower })
            ?? tokens.firstIndex(where: { $0.glosses.contains { $0.lowercased() == lower } })
    }
}

/// Draws sentences as inline SVG: the words in a line, a tag under each, the relations as square arcs above them with
/// their labels, an arrowhead at the dependent. Colours come from the help book's CSS (`svg.arcs`), so they follow
/// the light and dark appearance.
public enum ArcSVG {
    static let fontSize: CGFloat = 13
    static let tagFontSize: CGFloat = 10
    static let gap: CGFloat = 16
    static let levelHeight: CGFloat = 20
    static let margin: CGFloat = 6

    public static func render(_ sentences: [ArcSentence]) -> String {
        sentences.map(render).joined(separator: "\n")
    }

    static func render(_ sentence: ArcSentence) -> String {
        let font = CTFontCreateUIFontForLanguage(.system, fontSize, nil)!
        let tagFont = CTFontCreateUIFontForLanguage(.system, tagFontSize, nil)!
        let labelFont = CTFontCreateUIFontForLanguage(.system, tagFontSize, nil)!

        // Word positions.
        var centres: [CGFloat] = []
        var widths: [CGFloat] = []
        var x = margin
        for token in sentence.tokens {
            let width = max(measure(token.form, font), token.tag.map { measure($0, tagFont) } ?? 0,
                            token.glosses.map { measure($0, tagFont) }.max() ?? 0, 12)
            widths.append(width)
            centres.append(x + width / 2)
            x += width + gap
        }
        let totalWidth = max(x - gap + margin, 40)

        // Arc levels: an arc sits above every arc inside its span.
        let arcs = sentence.arcs.filter { $0.head != nil }
        let spans = arcs.map { (min($0.head!, $0.dependent), max($0.head!, $0.dependent)) }
        let order = spans.indices.sorted { (spans[$0].1 - spans[$0].0) < (spans[$1].1 - spans[$1].0) }
        var level = Array(repeating: 1, count: arcs.count)
        for index in order {
            let (low, high) = spans[index]
            for other in spans.indices where other != index {
                let (otherLow, otherHigh) = spans[other]
                let inside = otherLow >= low && otherHigh <= high && (otherHigh - otherLow) < (high - low)
                if inside { level[index] = max(level[index], level[other] + 1) }
            }
        }
        let hasRoot = sentence.arcs.contains { $0.head == nil }
        let maxLevel = max(level.max() ?? 0, hasRoot ? 1 : 0)
        let top = margin + 4
        let wordBaseline = top + CGFloat(maxLevel) * levelHeight + 14 + fontSize
        let wordTop = wordBaseline - fontSize - 2
        let tagBaseline = wordBaseline + tagFontSize + 4
        let hasTags = sentence.tokens.contains { $0.tag != nil }
        let glossLines = sentence.tokens.map(\.glosses.count).max() ?? 0
        let firstGlossBaseline = (hasTags ? tagBaseline : wordBaseline) + tagFontSize + 4
        let lastBaseline = glossLines > 0 ? firstGlossBaseline + CGFloat(glossLines - 1) * (tagFontSize + 3)
            : hasTags ? tagBaseline : wordBaseline
        var height = lastBaseline + margin + 2
        let glossBaseline = height + fontSize
        if sentence.gloss != nil { height = glossBaseline + margin }

        // Where each arc meets its words: spread over the middle of the word, by the position of the other end.
        var ends: [[(arc: Int, other: Int)]] = Array(repeating: [], count: sentence.tokens.count)
        for (index, arc) in arcs.enumerated() {
            ends[arc.head!].append((index, arc.dependent))
            ends[arc.dependent].append((index, arc.head!))
        }
        var endX: [Int: [Int: CGFloat]] = [:] // arc -> token -> x
        for (token, list) in ends.enumerated() {
            let sorted = list.sorted { $0.other < $1.other }
            let spread = min(widths[token] * 0.8, CGFloat(sorted.count - 1) * 7)
            for (position, item) in sorted.enumerated() {
                let offset = sorted.count == 1 ? 0 : -spread / 2 + spread * CGFloat(position) / CGFloat(sorted.count - 1)
                endX[item.arc, default: [:]][token] = centres[token] + offset
            }
        }

        var svg = "<svg class=\"arcs\" xmlns=\"http://www.w3.org/2000/svg\" width=\"\(f(totalWidth))\" height=\"\(f(height))\" "
            + "viewBox=\"0 0 \(f(totalWidth)) \(f(height))\" role=\"img\" aria-label=\""
            + HTML.escape(sentence.tokens.map(\.form).joined(separator: " ")) + "\">\n"
        var labels = ""
        for (index, arc) in arcs.enumerated() {
            let headX = endX[index]![arc.head!]!
            let dependentX = endX[index]![arc.dependent]!
            let y = wordTop - CGFloat(level[index]) * levelHeight
            svg += "<path class=\"arc\" d=\"M\(f(headX)) \(f(wordTop - 2))V\(f(y))H\(f(dependentX))V\(f(wordTop - 6))\"/>"
            svg += arrow(at: dependentX, wordTop - 2)
            let labelWidth = measure(arc.label, labelFont) + 6
            let labelX = (headX + dependentX) / 2
            labels += "<rect class=\"labelbg\" x=\"\(f(labelX - labelWidth / 2))\" y=\"\(f(y - 7))\" width=\"\(f(labelWidth))\" height=\"13\"/>"
            labels += "<text class=\"label\" x=\"\(f(labelX))\" y=\"\(f(y + 3.5))\">\(HTML.escape(arc.label))</text>\n"
        }
        for arc in sentence.arcs where arc.head == nil {
            let x = centres[arc.dependent]
            let y = top + 6
            svg += "<path class=\"arc\" d=\"M\(f(x)) \(f(y))V\(f(wordTop - 6))\"/>" + arrow(at: x, wordTop - 2)
            let labelWidth = measure(arc.label, labelFont) + 6
            labels += "<rect class=\"labelbg\" x=\"\(f(x - labelWidth / 2))\" y=\"\(f(y - 6))\" width=\"\(f(labelWidth))\" height=\"13\"/>"
            labels += "<text class=\"label\" x=\"\(f(x))\" y=\"\(f(y + 4.5))\">\(HTML.escape(arc.label))</text>\n"
        }
        svg += "\n" + labels
        for (index, token) in sentence.tokens.enumerated() {
            svg += "<text class=\"word\" x=\"\(f(centres[index]))\" y=\"\(f(wordBaseline))\">\(HTML.escape(token.form))</text>"
            if let tag = token.tag {
                svg += "<text class=\"tag\" x=\"\(f(centres[index]))\" y=\"\(f(tagBaseline))\">\(HTML.escape(tag))</text>"
            }
            for (line, gloss) in token.glosses.enumerated() {
                let y = firstGlossBaseline + CGFloat(line) * (tagFontSize + 3)
                svg += "<text class=\"wordgloss\" x=\"\(f(centres[index]))\" y=\"\(f(y))\">\(HTML.escape(gloss))</text>"
            }
            svg += "\n"
        }
        if let gloss = sentence.gloss {
            svg += "<text class=\"gloss\" x=\"\(f(margin))\" y=\"\(f(glossBaseline))\">\(HTML.escape(gloss))</text>\n"
        }
        return "<figure class=\"arcs\">" + svg + "</svg></figure>"
    }

    private static func arrow(at x: CGFloat, _ y: CGFloat) -> String {
        "<path class=\"head\" d=\"M\(f(x - 3.5)) \(f(y - 6))L\(f(x + 3.5)) \(f(y - 6))L\(f(x)) \(f(y))Z\"/>"
    }

    private static func measure(_ text: String, _ font: CTFont) -> CGFloat {
        let attributed = NSAttributedString(string: text, attributes: [kCTFontAttributeName as NSAttributedString.Key: font])
        let line = CTLineCreateWithAttributedString(attributed)
        return ceil(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private static func f(_ value: CGFloat) -> String {
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
    }
}
