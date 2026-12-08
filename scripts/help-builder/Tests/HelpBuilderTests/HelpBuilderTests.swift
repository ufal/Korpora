import XCTest
@testable import HelpBuilderCore

final class HelpBuilderTests: XCTestCase {
    func testTextAndCodeAreEscaped() {
        let html = MarkdownRenderer().render("A `[upos=\"VERB\"] > [deprel=\"obj\"]` & <b>bold</b>\n\n~~~\na < b\n~~~\n")
        XCTAssertTrue(html.contains("<code>[upos=&quot;VERB&quot;] &gt; [deprel=&quot;obj&quot;]</code>"), html)
        XCTAssertTrue(html.contains("<pre><code>a &lt; b"), html)
        XCTAssertTrue(html.contains("<b>bold</b>"), "raw HTML stays")
    }

    func testTables() {
        let html = MarkdownRenderer().render("| a | b |\n| --- | --- |\n| 1 | 2 |\n")
        XCTAssertTrue(html.contains("<table>") && html.contains("<td>1</td>"), html)
    }

    func testHeadingIDsFollowGitHub() {
        let html = HTML.addHeadingIDs("<h2>Dependency relations <span style=\"color:#d00\">★</span></h2><h2>Global functions</h2><h2>Global functions</h2>")
        XCTAssertTrue(html.contains("id=\"dependency-relations-\""), html)
        XCTAssertTrue(html.contains("id=\"global-functions\"") && html.contains("id=\"global-functions-1\""), html)
    }

    func testPandoLinks() {
        XCTAssertEqual(HelpBook.pandoLink("PANDO-CQL-Reference.md#values-and-regular-expressions", ref: "a7dbe56"),
                       "PANDO-CQL-Reference.html#values-and-regular-expressions")
        XCTAssertEqual(HelpBook.pandoLink("Installation.md", ref: "a7dbe56"),
                       "https://github.com/ufal/pando/blob/a7dbe56/wiki/Installation.md")
        XCTAssertEqual(HelpBook.pandoLink("../dev/PMLTQ-ROADMAP.md", ref: "a7dbe56"),
                       "https://github.com/ufal/pando/blob/a7dbe56/dev/PMLTQ-ROADMAP.md")
        XCTAssertEqual(HelpBook.pandoLink("https://example.org/x", ref: "a7dbe56"), "https://example.org/x")
    }

    func testUDLinks() {
        let entries: [String: [HelpBook.UDEntry]] = [
            "pos": [.init(name: "PROPN", file: "PROPN", title: "PROPN", shortdef: "proper noun"),
                    .init(name: "AUX", file: "AUX", title: "AUX", shortdef: "auxiliary")],
            "dep": [.init(name: "nsubj:pass", file: "nsubj-pass", title: "nsubj:pass", shortdef: ""),
                    .init(name: "aux", file: "aux", title: "aux", shortdef: "")],
            "feat": [.init(name: "Case", file: "Case", title: "Case", shortdef: "case")],
        ]
        func link(_ url: String, _ text: String = "", at site: String = "u/dep/") -> String {
            HelpBook.udLink(url, text: text, sitePath: site, entries: entries)
        }
        XCTAssertEqual(link("", "PROPN"), "../pos/PROPN.html")
        XCTAssertEqual(link("", "nsubj:pass"), "../dep/nsubj-pass.html")
        XCTAssertEqual(link("", "aux"), "../dep/aux.html", "the page's own kind first")
        XCTAssertEqual(link("", "Case=Nom"), "../feat/Case.html#Nom")
        XCTAssertEqual(link("u-feat/Case"), "../feat/Case.html")
        XCTAssertEqual(link("/u/feat/Case.html#Nom"), "../feat/Case.html#Nom")
        XCTAssertEqual(link("u/pos/index.html", at: ""), "../index.html#pos")
        XCTAssertEqual(link("../overview/complex-syntax.html#x"), "../overview/complex-syntax.html#x")
        XCTAssertEqual(link("/changes.html"), "https://universaldependencies.org/changes.html")
        XCTAssertEqual(link("tr-pos/ADV", at: "u/pos/"), "https://universaldependencies.org/tr/pos/ADV.html")
    }

    func testSDParse() throws {
        let sentences = try XCTUnwrap(ArcNotation.sdparse("""
        He came home , took a shower and went to bed .
        conj(came, took)
        punct(took, ,-4)
        root(ROOT, came)
        """))
        XCTAssertEqual(sentences.count, 1)
        XCTAssertEqual(sentences[0].arcs, [.init(head: 1, dependent: 4, label: "conj"), .init(head: 4, dependent: 3, label: "punct"),
                                           .init(head: nil, dependent: 1, label: "root")])
        let tagged = try XCTUnwrap(ArcNotation.sdparse("Mydoc/X[ExtPos=PROPN] (/PUNCT 2/NUM )/PUNCT\nflat(Mydoc, ))"))
        XCTAssertEqual(tagged[0].tokens.map(\.form), ["Mydoc", "(", "2", ")"])
        XCTAssertEqual(tagged[0].tokens[0].tag, "X[ExtPos=PROPN]")
        XCTAssertEqual(tagged[0].arcs, [.init(head: 0, dependent: 3, label: "flat")])
        XCTAssertNil(ArcNotation.sdparse("a b\nnsubj(a, nowhere)"), "a word that isn't there leaves the example as text")

        // Two gloss lines, word by word; relations named by the translation; a blank line before the relations.
        let glossed = try XCTUnwrap(ArcNotation.sdparse("三/NUM 个/NOUN 学生/NOUN \\n sān gè xuéshēng \\n three CLF student\n\nnummod(学生, 三)\nnummod(student, three)\nclf(three, CLF)"))
        XCTAssertEqual(glossed.count, 1)
        XCTAssertEqual(glossed[0].tokens[2].glosses, ["xuéshēng", "student"])
        XCTAssertEqual(glossed[0].arcs, [.init(head: 2, dependent: 0, label: "nummod"), .init(head: 0, dependent: 1, label: "clf")])
        let escaped = try XCTUnwrap(ArcNotation.sdparse("or a\\/k\\/a because/[ExtPos=ADP]\npunct(a/k/a, or)"))
        XCTAssertEqual(escaped[0].tokens.map(\.form), ["or", "a/k/a", "because"])
        XCTAssertEqual(escaped[0].tokens[2].tag, "[ExtPos=ADP]")
    }

    func testCoNLLU() throws {
        let sentences = try XCTUnwrap(ArcNotation.conllu("""
        # I wrote the letter.
        1   ja   ja   PRON   _   _   2   nsubj   _   _
        2   napisal   napisat'   VERB   _   _   0   root   _   _
        """))
        XCTAssertEqual(sentences[0].gloss, "I wrote the letter.")
        XCTAssertEqual(sentences[0].arcs, [.init(head: 1, dependent: 0, label: "nsubj"), .init(head: nil, dependent: 1, label: "root")])
        let svg = ArcSVG.render(sentences)
        XCTAssertTrue(svg.hasPrefix("<figure class=\"arcs\"><svg") && svg.contains(">nsubj</text>"), svg)
    }

    func testFrontMatter() {
        let (fields, body) = splitFrontMatter("---\nlayout: postag\ntitle: 'NOUN'\nshortdef: 'noun'\n---\n\n### Definition\n")
        XCTAssertEqual(fields["title"], "NOUN")
        XCTAssertEqual(fields["shortdef"], "noun")
        XCTAssertEqual(body, "\n### Definition\n")
    }
}
