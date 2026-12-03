import Foundation
import XCTest
@testable import KorporaEngine

/// A hit's sentences written back as CoNLL-U (docs/trees.md, step 4).
final class SentenceTreeCoNLLUTests: XCTestCase {
    func testASentenceIsWrittenAsCoNLLU() {
        let tree = SentenceTree(sentenceID: "s1", tokens: [
            .init(form: "Cats", attributes: ["lemma": "cat", "upos": "NOUN", "feats": "Number=Plur", "deprel": "nsubj"],
                  head: 1),
            .init(form: "sleep", attributes: ["lemma": "sleep", "upos": "VERB", "deprel": "root",
                                              "misc": "SpaceAfter=No"]),
            .init(form: ".", attributes: ["lemma": ".", "upos": "PUNCT", "deprel": "punct"], head: 1),
        ])
        XCTAssertEqual(tree.conllu(comments: ["corpus = test"]), """
            # sent_id = s1
            # text = Cats sleep.
            # corpus = test
            1\tCats\tcat\tNOUN\t_\tNumber=Plur\t2\tnsubj\t_\t_
            2\tsleep\tsleep\tVERB\t_\t_\t0\troot\t_\tSpaceAfter=No
            3\t.\t.\tPUNCT\t_\t_\t2\tpunct\t_\t_


            """)
    }

    func testAnInvalidTreeHasNoHeadsAndSaysWhy() {
        let tree = SentenceTree(tokens: [.init(form: "a", head: 1), .init(form: "b", head: 0)])
        let text = tree.conllu()
        XCTAssertTrue(text.contains("# invalid tree: "))
        XCTAssertTrue(text.contains("1\ta\t_\t_\t_\t_\t_\t_\t_\t_\n"))
        XCTAssertFalse(text.contains("sent_id"))
    }

    func testSeveralSentencesTheCommentsBeforeTheFirst() {
        let one = SentenceTree(tokens: [.init(form: "A")]), two = SentenceTree(tokens: [.init(form: "B")])
        let text = SentenceTree.conllu([one, two], comments: ["source = x"])
        XCTAssertEqual(text.components(separatedBy: "# source = x").count, 2)
        XCTAssertTrue(text.hasSuffix("1\tB\t_\t_\t_\t_\t0\t_\t_\t_\n\n"))
        XCTAssertFalse(text.contains("\t\t"), "no empty column")
    }
}
