import Foundation
import XCTest
@testable import KorporaEngine

/// A hit's dependency trees from pando's `fragment` (docs/trees.md): heads by id, one tree per sentence, the matched
/// words and their nodes, and a broken tree told apart from a good one.
final class SentenceTreeTests: XCTestCase {
    // MARK: Checking the heads

    func testAValidTreeAndAForestAreDrawable() {
        XCTAssertNil(SentenceTree.problem(heads: [1, 2, nil, 2]))
        XCTAssertNil(SentenceTree.problem(heads: [nil, 0, nil]), "two roots still draw")
        XCTAssertNil(SentenceTree.problem(heads: []))
    }

    func testABrokenTreeSaysWhy() {
        XCTAssertEqual(SentenceTree.problem(heads: [1, 0]), .noRoot)
        XCTAssertEqual(SentenceTree.problem(heads: [nil, 2, 1]), .cycle(1))
        XCTAssertEqual(SentenceTree.problem(heads: [nil, 1]), .cycle(1), "its own head")
        XCTAssertEqual(SentenceTree.problem(heads: [nil, 5]), .headOutside(1))
    }

    func testAnInvalidTreeKeepsItsWordsButNoHeads() {
        let tree = SentenceTree(tokens: [
            .init(form: "a", head: 1), .init(form: "b", head: 2), .init(form: "c", head: 1), .init(form: "d"),
        ])
        XCTAssertEqual(tree.problem, .cycle(1))
        XCTAssertFalse(tree.isValid)
        XCTAssertEqual(tree.tokens.map(\.form), ["a", "b", "c", "d"])
        XCTAssertTrue(tree.tokens.allSatisfy { $0.head == nil })
        XCTAssertNil(tree.depths)
        XCTAssertEqual(tree.problemDescription, "The heads go round in a circle through \u{201C}b\u{201D} (word 2).")
    }

    func testDepthsCountFromTheRoot() {
        let tree = SentenceTree(tokens: [
            .init(form: "the", head: 1), .init(form: "cat", head: 2), .init(form: "sleeps"), .init(form: "now", head: 2),
        ])
        XCTAssertEqual(tree.depths, [2, 1, 0, 1])
    }

    // MARK: Reading the fragment

    func testSentencesOfAFragment() {
        let xml = #"<s id="s-1"><tok id="w-1" head="w-2">A</tok> <tok id="w-2">b</tok></s><s id="s-2"><tok id="w-3">c</tok></s>"#
        let sentences = PandoFragment.sentences(xml)
        XCTAssertEqual(sentences.map(\.id), ["s-1", "s-2"])
        XCTAssertEqual(sentences.map { $0.tokens.map { $0["form"] ?? "" } }, [["A", "b"], ["c"]])
        XCTAssertEqual(PandoFragment.sentences(#"<tok id="w-1">x</tok>"#).map(\.tokens.count), [1], "no <s>: one sentence")
        XCTAssertTrue(PandoFragment.sentences("").isEmpty)
    }

    func testHeadsAreFoundByIdWithinTheirOwnSentence() {
        // A corpus's own ids repeat in every sentence: "2" must be the head in the same sentence.
        let hit: [String: Any] = [
            "match_start": 10, "match_end": 10,
            "context": ["left": "the", "match": "cat", "right": "sleeps . a dog"],
            "tokens": [["pos": 10]],
            "fragment": #"<s id="s-1"><tok id="1" deprel="det" head="2">the</tok> <tok id="2" deprel="nsubj" head="3">cat</tok> "#
                + #"<tok id="3" deprel="root">sleeps</tok> <tok id="4" deprel="punct" head="3">.</tok></s>"#
                + #"<s id="s-2"><tok id="1" deprel="det" head="2">a</tok> <tok id="2" deprel="root">dog</tok></s>"#,
        ]
        let trees = SentenceTree.trees(fromHit: hit, nodeCount: 1)
        XCTAssertEqual(trees.count, 2)
        XCTAssertEqual(trees[0].tokens.map(\.head), [1, 2, nil, 2])
        XCTAssertEqual(trees[1].tokens.map(\.head), [1, nil])
        XCTAssertEqual(trees[0].tokens.map(\.isMatch), [false, true, false, false])
        XCTAssertEqual(trees[0].tokens[1].node, 0)
        XCTAssertEqual(trees[0].tokens[1].relation, "nsubj")
        XCTAssertEqual(trees[0].tokens[1].attributes["id"], nil, "id and head are the tree's, not attributes")
        XCTAssertEqual(trees[0].sentenceID, "s-1")
        XCTAssertTrue(trees.allSatisfy(\.isValid))
    }

    func testAHeadOutsideTheSentenceMakesItInvalid() {
        let hit: [String: Any] = [
            "match_start": 0, "match_end": 0, "context": ["left": "", "match": "a", "right": "b"], "tokens": [["pos": 0]],
            "fragment": #"<s><tok id="w-1" head="w-9">a</tok> <tok id="w-2" head="w-1">b</tok></s>"#,
        ]
        let tree = SentenceTree.trees(fromHit: hit, nodeCount: 1)[0]
        XCTAssertEqual(tree.problem, .headOutside(0))
        XCTAssertEqual(tree.problemDescription, "The head of \u{201C}a\u{201D} (word 1) is not in the sentence.")
    }

    // MARK: Through pando

    private func concordance(_ query: String, conllu: String = TestPando.tinyConllu) async throws
        -> (any ConcordanceHandle, CorpusInfo, TestPando.Sandbox) {
        let box = try TestPando.Sandbox()
        let engine = try await TestPando.buildCorpus("Trees", conllu: conllu, in: box)
        let corpus = try await engine.openCorpus(name: "Trees")
        return (try await engine.openConcordance(query: query, in: corpus), try await corpus.info(), box)
    }

    func testAHitHasItsWholeSentenceWithHeads() async throws {
        let (live, info, box) = try await concordance(#"[lemma="fish"]"#)
        _ = box
        XCTAssertTrue(info.hasDependencies)
        let trees = try await live.sentenceTrees(forViewRow: 0, attributes: ["lemma", "upos"])
        XCTAssertEqual(trees.count, 1)
        let tree = trees[0]
        XCTAssertEqual(tree.tokens.map(\.form), ["the", "cat", "eats", "fish"])
        XCTAssertEqual(tree.tokens.map(\.head), [1, 2, nil, 2])
        XCTAssertEqual(tree.tokens.map(\.relation), ["det", "nsubj", "root", "obj"])
        XCTAssertEqual(tree.tokens.map(\.isMatch), [false, false, false, true])
        XCTAssertEqual(tree.tokens[3].attributes["upos"], "NOUN")
        XCTAssertEqual(tree.tokens[3].attributes["lemma"], "fish")
        XCTAssertNil(tree.problem)
    }

    func testTheNodesOfADependencyQuery() async throws {
        // The subject stands before its verb, and is the query's second node.
        let (live, _, box) = try await concordance(#"[upos="VERB"] > [deprel="nsubj"]"#)
        _ = box
        let tree = try await live.sentenceTrees(forViewRow: 0, attributes: [])[0]
        XCTAssertEqual(tree.tokens.map(\.node), [nil, 1, 0, nil])
        XCTAssertEqual(tree.tokens.map(\.isMatch), [false, true, true, false])
    }

    func testAHitAcrossASentenceBoundaryHasBothTrees() async throws {
        let (live, _, box) = try await concordance(#"[lemma="fish"][lemma="a"]"#)
        _ = box
        let trees = try await live.sentenceTrees(forViewRow: 0, attributes: [])
        XCTAssertEqual(trees.map { $0.tokens.map(\.form) }, [["the", "cat", "eats", "fish"], ["a", "dog", "eats", "meat"]])
        XCTAssertEqual(trees.map { $0.tokens.map(\.isMatch) }, [[false, false, false, true], [true, false, false, false]])
        XCTAssertEqual(trees[1].tokens.map(\.head), [1, 2, nil, 2])
    }

    /// "A hearing is scheduled on the issue today": "issue" hangs on "hearing", across "scheduled" (non-projective).
    func testANonProjectiveTreeIsValid() async throws {
        let conllu = """
            # sent_id = np
            1\tA\ta\tDET\t_\t_\t2\tdet\t_\t_
            2\thearing\thearing\tNOUN\t_\t_\t4\tnsubj:pass\t_\t_
            3\tis\tbe\tAUX\t_\t_\t4\taux:pass\t_\t_
            4\tscheduled\tschedule\tVERB\t_\t_\t0\troot\t_\t_
            5\ton\ton\tADP\t_\t_\t7\tcase\t_\t_
            6\tthe\tthe\tDET\t_\t_\t7\tdet\t_\t_
            7\tissue\tissue\tNOUN\t_\t_\t2\tnmod\t_\t_
            8\ttoday\ttoday\tNOUN\t_\t_\t4\tobl:tmod\t_\t_


            """
        let (live, _, box) = try await concordance(#"[lemma="issue"]"#, conllu: conllu)
        _ = box
        let tree = try await live.sentenceTrees(forViewRow: 0, attributes: [])[0]
        XCTAssertEqual(tree.tokens.map(\.head), [1, 3, 3, nil, 6, 6, 1, 3])
        XCTAssertTrue(tree.isValid)
        XCTAssertEqual(tree.depths, [2, 1, 1, 0, 3, 3, 2, 1])
    }
}
