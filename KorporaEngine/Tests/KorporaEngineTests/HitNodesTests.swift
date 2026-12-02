import Foundation
import XCTest
@testable import KorporaEngine

final class HitNodesTests: XCTestCase {
    func testTokensAreInQueryOrderAndPointAtTheirWords() async throws {
        let box = try TestPando.Sandbox()
        let engine = try await TestPando.buildCorpus("Tiny", conllu: TestPando.tinyConllu, in: box)
        let corpus = try await engine.openCorpus(name: "Tiny")
        // The subject stands before its verb in the sentence, and is the query's second token.
        let live = try await engine.openConcordance(query: #"[upos="VERB"] > [deprel="nsubj"]"#, in: corpus)
        let hit = try await live.hitNodes(forViewRow: 0, context: 5, attributes: ["lemma", "upos"])
        XCTAssertEqual(hit.tokens.count, 2)
        let verb = hit.tokens[0], subject = hit.tokens[1]
        XCTAssertEqual(hit.words[verb.wordIndex], "eats")
        XCTAssertEqual(verb.attributes["upos"], "VERB")
        XCTAssertEqual(verb.attributes["lemma"], "eat")
        XCTAssertTrue(["cat", "dog"].contains(hit.words[subject.wordIndex]))
        XCTAssertLessThan(subject.wordIndex, verb.wordIndex)
        XCTAssertTrue(hit.matchRange.contains(verb.wordIndex) && hit.matchRange.contains(subject.wordIndex))
    }

    func testContextWordsAroundTheHit() async throws {
        let box = try TestPando.Sandbox()
        let engine = try await TestPando.buildCorpus("Cats", conllu: TestPando.catsConllu, in: box)
        let corpus = try await engine.openCorpus(name: "Cats")
        let live = try await engine.openConcordance(query: #"[lemma="cat"]"#, in: corpus)
        let hit = try await live.hitNodes(forViewRow: 0, context: 2, attributes: [])
        XCTAssertEqual(hit.words[hit.tokens[0].wordIndex], "cat")
        XCTAssertEqual(hit.matchRange.count, 1)
        XCTAssertEqual(Array(hit.words.prefix(3)), ["the", "big", "cat"])
        XCTAssertEqual(hit.tokens[0].wordIndex, 2)
        XCTAssertEqual(hit.words[3], "sleeps")
    }

    func testAHitThatIsNotThereIsAnError() async throws {
        let box = try TestPando.Sandbox()
        let engine = try await TestPando.buildCorpus("Tiny", conllu: TestPando.tinyConllu, in: box)
        let corpus = try await engine.openCorpus(name: "Tiny")
        let live = try await engine.openConcordance(query: #"[upos="VERB"]"#, in: corpus)
        do {
            _ = try await live.hitNodes(forViewRow: 99, context: 2, attributes: [])
            XCTFail("expected an error")
        } catch {}
    }

    // The lines of the concordance say which word each node matched (docs/concordance-nodes.md).
    func testConcordanceTokensCarryTheirNode() async throws {
        let box = try TestPando.Sandbox()
        let engine = try await TestPando.buildCorpus("Tiny", conllu: TestPando.tinyConllu, in: box)
        let corpus = try await engine.openCorpus(name: "Tiny")
        let live = try await engine.openConcordance(query: #"[upos="VERB"] > [deprel="nsubj"]"#, in: corpus)
        let line = try await live.kwicLines(range: 0..<1, leftContext: "-3", rightContext: "3", kwicAttr: "form",
                                            secondaryAttributes: [])[0]
        // The subject (node 1) stands before its verb (node 0); no context word belongs to a node.
        XCTAssertEqual(line.kwicTokens.compactMap(\.node), [1, 0])
        XCTAssertEqual(line.kwicTokens.first(where: { $0.node == 0 })?.word, "eats")
        XCTAssertTrue((line.leftTokens + line.rightTokens).allSatisfy { $0.node == nil })
    }

    func testNoNodesWhenTheHitsTokensCantBeToldApart() async throws {
        let box = try TestPando.Sandbox()
        let engine = try await TestPando.buildCorpus("Tiny", conllu: TestPando.tinyConllu, in: box)
        let corpus = try await engine.openCorpus(name: "Tiny")
        // A repeat mark: the number of tokens a hit has is not the number of nodes.
        let live = try await engine.openConcordance(query: #"[upos="DET"] [upos="NOUN"]{1,2}"#, in: corpus)
        let line = try await live.kwicLines(range: 0..<1, leftContext: "-1", rightContext: "1", kwicAttr: "form",
                                            secondaryAttributes: [])[0]
        XCTAssertTrue(line.kwicTokens.allSatisfy { $0.node == nil })
        // One plain token: it is node 0.
        let one = try await engine.openConcordance(query: #"[upos="VERB"]"#, in: corpus)
        let single = try await one.kwicLines(range: 0..<1, leftContext: "-1", rightContext: "1", kwicAttr: "form",
                                             secondaryAttributes: [])[0]
        XCTAssertEqual(single.kwicTokens.map(\.node), [0])
    }
}
