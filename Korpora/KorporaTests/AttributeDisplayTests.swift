import Foundation
import Testing
import KorporaEngine
@testable import Korpora

/// docs/concordance-nodes.md: attributes shown separately for the match, the context and each node.
@MainActor @Suite struct AttributeDisplayTests {
    private let type = "cz.cuni.mff.ufal.korpora.concordance"

    @Test func aPartWithoutListsOfItsOwnFollowsTheMatch() {
        var display = AttributeDisplay(match: AttributePlacement(inline: ["upos"], tooltip: ["lemma"]))
        #expect(display.effectiveContext == display.match)
        display.context = AttributePlacement(inline: [], tooltip: ["feats"])
        #expect(display.effectiveContext.tooltip == ["feats"])
        #expect(display.match.inline == ["upos"])
    }

    @Test func everythingAnyPartShowsIsFetchedOnceInFirstSeenOrder() {
        let display = AttributeDisplay(
            match: AttributePlacement(inline: ["upos"], tooltip: ["lemma"]),
            context: AttributePlacement(inline: ["lemma"], tooltip: []),
            nodes: [1: AttributePlacement(inline: ["deprel", "upos"], tooltip: []), 0: AttributePlacement(inline: ["xpos"], tooltip: [])])
        #expect(display.allAttributes == ["upos", "lemma", "xpos", "deprel"])
    }

    @Test func anAttributeTheCorpusDoesNotHaveIsDroppedEverywhere() {
        let display = AttributeDisplay(
            match: AttributePlacement(inline: ["upos", "gone"]), context: AttributePlacement(tooltip: ["gone"]),
            nodes: [0: AttributePlacement(inline: ["gone", "lemma"])])
        let kept = display.keeping { $0 != "gone" }
        #expect(kept.match.inline == ["upos"])
        #expect(kept.context?.tooltip == [])
        #expect(kept.nodes[0]?.inline == ["lemma"])
    }

    @Test func aNodeWordTakesItsOwnAttributesAndTheOthersTheMatchs() {
        let tokens = [
            KWICToken(word: "eats", secondaryAttributes: ["upos": "VERB", "deprel": "root"], node: 0),
            KWICToken(word: "and", secondaryAttributes: ["upos": "CCONJ", "deprel": "cc"], isMatch: false),
            KWICToken(word: "cat", secondaryAttributes: ["upos": "NOUN", "deprel": "nsubj"], node: 1),
        ]
        let line = KWICFormatter.displayLine(
            for: tokens, inlineAttributes: ["upos"], tooltipAttributes: [],
            nodePlacements: [1: AttributePlacement(inline: ["deprel"])])
        #expect(line.segments.map(\.text) == ["eats", "/VERB", " ", "and", "/CCONJ", " ", "cat", "/nsubj"])
        // A node with an empty list of its own shows nothing beside its word.
        let bare = KWICFormatter.displayLine(
            for: tokens, inlineAttributes: ["upos"], tooltipAttributes: [], nodePlacements: [0: AttributePlacement()])
        #expect(bare.segments.map(\.text).prefix(3) == ["eats", " ", "and"])
    }

    @Test func theListsOfTheContextAndTheNodesSurviveSavingAndOldDocumentsFollowTheMatch() throws {
        let doc = ConcordanceDocument()
        doc.corpusName = "c"
        doc.initialQuery = "[] > []"
        doc.attributeDisplay = AttributeDisplay(
            match: AttributePlacement(inline: ["upos"], tooltip: ["lemma"]),
            context: AttributePlacement(inline: [], tooltip: ["feats"]),
            nodes: [1: AttributePlacement(inline: ["deprel"], tooltip: [])])
        let data = try doc.data(ofType: type)
        let again = ConcordanceDocument()
        try again.read(from: data, ofType: type)
        #expect(again.attributeDisplay == doc.attributeDisplay)

        let old = #"{"formatVersion":3,"engine":"pando","corpusName":"c","initialQuery":"[]","leftContext":"-5","rightContext":"5","kwicAttr":"form","inlineAttributes":["upos"],"operations":[]}"#
        let before = ConcordanceDocument()
        try before.read(from: Data(old.utf8), ofType: type)
        #expect(before.attributeDisplay.match.inline == ["upos"])
        #expect(before.attributeDisplay.context == nil)
        #expect(before.attributeDisplay.nodes.isEmpty)
        #expect(before.attributeDisplay.effectiveContext.inline == ["upos"])
    }
}
