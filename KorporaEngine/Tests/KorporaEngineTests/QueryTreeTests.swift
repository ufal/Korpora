import Foundation
import XCTest
@testable import KorporaEngine

/// A query's tokens as a tree (docs/trees.md, step 6).
final class QueryTreeTests: XCTestCase {
    private func edges(_ query: String) -> [String] {
        let tree = QueryTree(query)
        return tree.edges.map { edge in
            func name(_ vertex: Int) -> String { tree.vertices[vertex].node.map { tree.nodes.nodes[$0].name } ?? "?" }
            return "\(name(edge.head))\(edge.relation == .child ? ">" : ">>")\(edge.isNegated ? "!" : "")\(name(edge.dependent))"
                + (edge.layer.map { ":\($0)" } ?? "")
        }
    }

    func testChildAndDescendantBothWays() {
        XCTAssertEqual(edges(#"v:[upos="VERB"] > o:[deprel="obj"]"#), ["v>o"])
        XCTAssertEqual(edges(#"o:[deprel="obj"] < v:[upos="VERB"]"#), ["v>o"])
        XCTAssertEqual(edges(#"v:[upos="VERB"] >> n:[upos="NOUN"]"#), ["v>>n"])
        XCTAssertEqual(edges(#"n:[upos="NOUN"] << v:[upos="VERB"]"#), ["v>>n"])
        XCTAssertTrue(QueryTree(#"[upos="VERB"] > [deprel="obj"]"#).isDependencyQuery)
    }

    func testAChainIsReadPairByPair() {
        XCTAssertEqual(edges(#"a:[] > b:[] > c:[]"#), ["a>b", "b>c"])
        XCTAssertEqual(edges(#"a:[] > b:[] < c:[]"#), ["a>b", "c>b"], "two heads: both edges")
        XCTAssertEqual(QueryTree(#"a:[] > b:[] < c:[]"#).heads, [nil, 0, nil], "the first is its place")
    }

    func testSameHeadHangsUnderTheHeadOrAnUnnamedOne() {
        XCTAssertEqual(edges(#"v:[upos="VERB"] > s:[deprel="nsubj"] ~ o:[deprel="obj"] ~ i:[deprel="iobj"]"#),
                       ["v>s", "v>o", "v>i"])
        let tree = QueryTree(#"s:[deprel="nsubj"] ~ o:[deprel="obj"]"#)
        XCTAssertEqual(edges(#"s:[deprel="nsubj"] ~ o:[deprel="obj"]"#), ["?>s", "?>o"])
        XCTAssertEqual(tree.vertices.count, 3)
        XCTAssertNil(tree.vertices[2].node)
    }

    func testSameHeadTakesAHeadNamedLaterInTheChain() {
        // pando reads `o ~ a < v` as `v > o ~ a` (420,929 hits both on UD, 2026-12-03): no unnamed head, v heads both.
        let tree = QueryTree(#"o:[deprel="obj"] ~ a:[deprel="advmod"] < v:[upos="VERB"]"#)
        XCTAssertEqual(edges(#"o:[deprel="obj"] ~ a:[deprel="advmod"] < v:[upos="VERB"]"#), ["v>a", "v>o"])
        XCTAssertEqual(tree.vertices.count, 3)
        // A run passes the head along it: the same as `v > s ~ o ~ a` (234,052 hits both).
        XCTAssertEqual(edges(#"s:[deprel="nsubj"] ~ o:[deprel="obj"] ~ a:[deprel="advmod"] < v:[upos="VERB"]"#),
                       ["v>a", "v>o", "v>s"])
        // A dependent continuing the chain doesn't give the pair a head.
        XCTAssertEqual(edges(#"s:[deprel="nsubj"] ~ o:[deprel="obj"] > d:[deprel="det"]"#), ["o>d", "?>s", "?>o"])
    }

    func testANegatedNodeIsLeftOut() {
        let without = QueryTree(#"v:[upos="VERB"] !> o:[deprel="obj"]"#)
        XCTAssertEqual(edges(#"v:[upos="VERB"] !> o:[deprel="obj"]"#), ["v>!o"])
        XCTAssertTrue(without.vertices[1].isNegated)
        XCTAssertFalse(without.vertices[0].isNegated)
        let notUnder = QueryTree(#"o:[deprel="obj"] !< v:[upos="VERB"]"#)
        XCTAssertEqual(edges(#"o:[deprel="obj"] !< v:[upos="VERB"]"#), ["v>!o"])
        XCTAssertTrue(notUnder.vertices[0].isNegated)
    }

    /// As pando reads a negation in a chain (checked on UD, pando 0.4.11): the dependent is left out, unless another
    /// dependency operator ties it to the chain; then the head.
    func testInAChainTheNodeLeftOutIsTheOneNothingElseHangsOn() {
        // `[upos="VERB"] !> [deprel="obj"] > [deprel="advmod"]`: an obj with no verb as its head, and its advmod.
        let chained = QueryTree(#"v:[upos="VERB"] !> o:[deprel="obj"] > a:[deprel="advmod"]"#)
        XCTAssertEqual(chained.vertices.map(\.isNegated), [true, false, false])
        XCTAssertEqual(edges(#"v:[upos="VERB"] !> o:[deprel="obj"] > a:[deprel="advmod"]"#), ["v>!o", "o>a"])
        XCTAssertTrue(chained.leavesOutHead(chained.edges[0]))
        // `[deprel="obj"] !< [upos="VERB"] > [deprel="advmod"]`: a verb with no obj, and its advmod.
        let verb = QueryTree(#"o:[deprel="obj"] !< v:[upos="VERB"] > a:[deprel="advmod"]"#)
        XCTAssertEqual(verb.vertices.map(\.isNegated), [true, false, false])
        XCTAssertFalse(verb.leavesOutHead(verb.edges[0]))
        // `V > S !< N`: the subject, its head not a noun.
        let subject = QueryTree(#"v:[upos="VERB"] > s:[deprel="nsubj"] !< n:[upos="NOUN"]"#)
        XCTAssertEqual(subject.vertices.map(\.isNegated), [false, false, true])
        XCTAssertEqual(subject.heads, [nil, 0, nil], "placed under its head in the hit, not the one left out")
        // A sequence doesn't tie: `V !> O [punct]` still leaves out the obj.
        XCTAssertEqual(QueryTree(#"[upos="VERB"] !> [deprel="obj"] [deprel="punct"]"#).vertices.map(\.isNegated),
                       [false, true, false])
    }

    func testASequenceAndOtherTextAreNotEdges() {
        XCTAssertEqual(edges(#"[upos="ADJ"] [upos="NOUN"]"#), [])
        XCTAssertFalse(QueryTree(#"[upos="ADJ"] [upos="NOUN"]"#).isDependencyQuery)
        XCTAssertEqual(edges(#"[upos="NOUN"]"#), [])
        // Comparisons inside a token and nested relations are not operators between tokens.
        XCTAssertEqual(edges(#"[upos="VERB" & child [upos="ADV"]] [lemma<"b"]"#), [])
        // `::` conditions and later steps are not either.
        XCTAssertEqual(edges(#"a:[] > b:[] :: a.lemma = b.lemma; freq by a.lemma"#), ["a>b"])
        XCTAssertFalse(QueryTree("PMLTQ a-node [ ]").isDependencyQuery)
    }

    func testUnnamedTokensGetTheirLettersAndALayerIsKept() {
        XCTAssertEqual(edges(#"[upos="VERB"] >:deps [deprel="obj"]"#), ["a>b:deps"])
        XCTAssertEqual(edges(#"[upos="ADJ"]? [upos="NOUN"] < [upos="VERB"]"#), ["c>b"])
    }

    func testConditionsAreShortenedForALabel() {
        let tree = QueryTree(#"v:[upos = "VERB" & lemma="be|have"] > [] > [deprel="obj" & feats/Case="Acc" & upos="NOUN" & lemma="x"]"#)
        XCTAssertEqual(tree.conditions(of: 0), ["upos=VERB", #"lemma="be|have""#])
        XCTAssertEqual(tree.conditions(of: 1), ["any word"])
        XCTAssertEqual(tree.conditions(of: 2), ["deprel=obj", "feats/Case=Acc", "+2 more"])
        XCTAssertEqual(QueryTree(#"[upos="VERB" & child [upos="ADV" & lemma="x"]]"#).conditions(of: 0),
                       ["upos=VERB", #"child [upos="ADV" & lemma="x"]"#])
        XCTAssertEqual(QueryTree.shortened(#"lemma != "x""#), "lemma!=x")
        XCTAssertEqual(QueryTree.shortened(#"lemma="a b""#), #"lemma="a b""#)
    }
}
