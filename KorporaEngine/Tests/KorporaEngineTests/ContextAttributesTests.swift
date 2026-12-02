import Foundation
import XCTest
@testable import KorporaEngine

/// The attributes of the words around a hit, read with pando's `fragment` option (docs/concordance-nodes.md).
final class PandoFragmentTests: XCTestCase {
    func testTokensWithAttributesInOrderAcrossSentences() {
        let xml = #"<s id="s-1"><tok id="w-17" lemma="narrow" head="w-18">narrow</tok> <tok id="w-19" lemma=".">.</tok></s> "#
            + #"<s id="s-2"><tok id="w-20" lemma="the" upos="DET" head="w-21">The</tok></s>"#
        let tokens = PandoFragment.tokens(xml)
        XCTAssertEqual(tokens.map { $0["form"] }, ["narrow", ".", "The"])
        XCTAssertEqual(tokens.map { $0["lemma"] }, ["narrow", ".", "the"])
        XCTAssertEqual(tokens[2]["upos"], "DET")
        XCTAssertNil(tokens[1]["head"], "a value pando leaves out is absent")
    }

    func testEscapedValuesAreDecoded() {
        let xml = #"<s id="s-1"><tok id="w-1" lemma="&quot;&amp;lt;&quot;" feats="A=B|C=&lt;D&gt;">R&amp;D</tok></s>"#
        let token = PandoFragment.tokens(xml).first
        XCTAssertEqual(token?["form"], "R&D")
        XCTAssertEqual(token?["lemma"], "\"&lt;\"")
        XCTAssertEqual(token?["feats"], "A=B|C=<D>")
    }

    func testEmptyFragmentHasNoTokens() {
        XCTAssertTrue(PandoFragment.tokens("").isEmpty)
    }

    func testContextSplitsAroundTheMatchAndChecksTheWords() {
        let xml = #"<s id="s-1"><tok id="w-1" lemma="a">a</tok> <tok id="w-2" lemma="b">b</tok> "#
            + #"<tok id="w-3" lemma="c">c</tok> <tok id="w-4" lemma="d">d</tok></s>"#
        let hit: [String: Any] = ["fragment": xml, "match_start": 1, "match_end": 2]
        let around = PandoFragment.context(of: hit, left: ["a"], right: ["d"])
        XCTAssertEqual(around?.left.map { $0["lemma"] }, ["a"])
        XCTAssertEqual(around?.right.map { $0["lemma"] }, ["d"])
        XCTAssertNil(PandoFragment.context(of: hit, left: ["x"], right: ["d"]), "other words: no attributes rather than wrong ones")
        XCTAssertNil(PandoFragment.context(of: hit, left: [], right: ["d"]), "a count that doesn't add up")
        XCTAssertNil(PandoFragment.context(of: ["match_start": 1], left: ["a"], right: []), "no fragment")
    }
}

/// The same through a concordance on the cats fixture: windowed, loaded and ordered by pando.
final class ContextAttributesTests: XCTestCase {
    private var box: TestPando.Sandbox!
    private var engine: PandoEngine!
    private var corpus: (any CorpusHandle)!

    /// Every word of the fixture with its lemma.
    private let lemmas = ["the": "the", "big": "big", "cat": "cat", "sleeps": "sleep", "a": "a", "small": "small",
                          "eats": "eat", "one": "one", "runs": "run", "my": "my", "Sleeps": "sleep"]

    override func setUp() async throws {
        box = try TestPando.Sandbox()
        engine = try await TestPando.buildCorpus("Cats", conllu: TestPando.catsConllu, in: box)
        corpus = try await engine.openCorpus(name: "Cats")
    }

    private func cats(limit: Int = 100) async throws -> any ConcordanceHandle {
        try await engine.openConcordance(query: #"[lemma="cat"]"#, in: corpus, limit: limit)
    }

    private func lines(_ live: any ConcordanceHandle, context: Int = 2, attributes: [String] = ["lemma", "upos"])
        async throws -> [KWICLine] {
        try await live.kwicLines(leftContext: "-\(context)", rightContext: "\(context)", kwicAttr: "form",
                                 secondaryAttributes: attributes)
    }

    /// Every context word has its own lemma; returns how many context words there were.
    @discardableResult
    private func assertContextLemmas(_ lines: [KWICLine], file: StaticString = #filePath, line: UInt = #line) -> Int {
        var count = 0
        for kwic in lines {
            for token in kwic.leftTokens + kwic.rightTokens {
                XCTAssertEqual(token.secondaryAttributes["lemma"], lemmas[token.word], "\(token.word) in \(kwic.kwic)",
                               file: file, line: line)
                count += 1
            }
        }
        return count
    }

    func testWindowedLinesHaveContextAttributes() async throws {
        let all = try await lines(try await cats())
        XCTAssertEqual(all.count, 5)
        XCTAssertGreaterThan(assertContextLemmas(all), 0)
        XCTAssertEqual(all[0].leftTokens.map(\.word), ["the", "big"])
        XCTAssertEqual(all[0].leftTokens.map { $0.secondaryAttributes["upos"] }, ["DET", "ADJ"])
        // The last hit is a sentence of its own: its left words come from the sentence before.
        XCTAssertEqual(all[4].leftTokens.map { $0.secondaryAttributes["lemma"] }, ["cat", "sleep"])
    }

    func testNoAttributesAskedNoneOnTheContext() async throws {
        let all = try await lines(try await cats(), attributes: [])
        XCTAssertTrue((all[0].leftTokens + all[0].rightTokens).allSatisfy { $0.secondaryAttributes.isEmpty })
    }

    func testOnlyTheAttributesAskedFor() async throws {
        let all = try await lines(try await cats(), attributes: ["upos"])
        XCTAssertEqual(all[0].rightTokens.first?.secondaryAttributes, ["upos": "VERB"])
    }

    func testLoadedLinesHaveContextAttributesAfterAnInMemorySort() async throws {
        let live = try await cats()
        try await live.sort(SortCriteria(levels: [SortLevel(attribute: "form", anchor: .left, span: 1)]), unique: false)
        let sorted = try await lines(live)
        XCTAssertEqual(sorted.count, 5)
        XCTAssertGreaterThan(assertContextLemmas(sorted), 0)
        // A wider context than was read the first time is read again.
        let wider = try await lines(live, context: 3)
        XCTAssertTrue(wider.contains { $0.leftTokens.count == 3 })
        assertContextLemmas(wider)
        XCTAssertTrue(wider.allSatisfy { kwic in kwic.leftTokens.allSatisfy { $0.secondaryAttributes["lemma"] != nil } })
    }

    func testLoadedLinesInSentenceContext() async throws {
        let live = try await cats()
        try await live.shuffle()
        let sentence = try await live.kwicLines(leftContext: "-1:s", rightContext: "1:s", kwicAttr: "form",
                                                secondaryAttributes: ["lemma"])
        XCTAssertGreaterThan(assertContextLemmas(sentence), 0)
    }

    func testResultOrderedByPandoHasContextAttributes() async throws {
        // Larger than the limit: pando sorts it (and pages it with `cat`) or shuffles it.
        let sorted = try await cats(limit: 2)
        try await sorted.sort(SortCriteria(levels: [SortLevel(attribute: "form", anchor: .right, span: 1)]), unique: false)
        let sortedLines = try await lines(sorted)
        XCTAssertGreaterThan(assertContextLemmas(sortedLines), 0)
        let shuffled = try await cats(limit: 2)
        try await shuffled.shuffle()
        let shuffledLines = try await lines(shuffled)
        XCTAssertGreaterThan(assertContextLemmas(shuffledLines), 0)
    }
}
