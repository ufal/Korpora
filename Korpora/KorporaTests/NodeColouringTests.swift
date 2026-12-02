import AppKit
import Foundation
import Testing
import KorporaEngine
@testable import Korpora

/// docs/concordance-nodes.md: the words a query's tokens matched, in the colours of the frequency composer.
@MainActor @Suite struct NodeColouringTests {
    @Test func aWordKnowsItsNodeAndTheTooltipSaysWhich() {
        let tokens = [
            KWICToken(word: "eats", secondaryAttributes: ["lemma": "eat"], node: 0),
            KWICToken(word: "and", secondaryAttributes: [:], isMatch: false),
            KWICToken(word: "cat", secondaryAttributes: ["lemma": "cat"], node: 1),
        ]
        let line = KWICFormatter.displayLine(
            for: tokens, inlineAttributes: [], tooltipAttributes: ["lemma"], nodeNames: ["verb", "b"])
        #expect(line.segments.map(\.node) == [0, nil, nil, nil, 1])
        #expect(line.tokenTooltips.map(\.text) == ["node verb, lemma: eat", "node b, lemma: cat"])
    }

    @Test func withoutNamesThereAreNoNodeTooltips() {
        let tokens = [KWICToken(word: "cat", secondaryAttributes: [:], node: 0)]
        let line = KWICFormatter.displayLine(for: tokens, inlineAttributes: [], tooltipAttributes: [])
        #expect(line.tokenTooltips.isEmpty)
        #expect(line.segments.first?.node == 0)
    }

    @Test func aNodeWordIsDrawnInItsColourOnlyWhenAsked() {
        let segments = [KWICDisplaySegment(text: "eats", kind: .word, node: 1)]
        func colour(_ colourNodes: Bool) -> NSColor? {
            let cell = KWICCellView()
            cell.configure(displayLine: KWICDisplayLine(segments: segments, tokenTooltips: []), alignment: .center,
                           style: .highlighted, colourNodes: colourNodes)
            return cell.textField?.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        }
        #expect(colour(true) == NodeColors.color(at: 1))
        #expect(colour(false) == AppSettings.shared.matchColor)
    }

    @Test func aQueryFieldTintsItsTokensOnlyFromTwo() {
        let two = CQLQueryField.nodeTints(for: #"[upos="VERB"] > [deprel="obj"]"#, enabled: true)
        #expect(two.map(\.range) == [NSRange(location: 0, length: 13), NSRange(location: 16, length: 14)])
        #expect(CQLQueryField.nodeTints(for: #"[upos="VERB"]"#, enabled: true).isEmpty)
        #expect(CQLQueryField.nodeTints(for: #"[upos="VERB"] > [deprel="obj"]"#, enabled: false).isEmpty)
        #expect(CQLQueryField.nodeTints(for: "MANATEE [word=\"a\"] [word=\"b\"]", enabled: true).isEmpty)
    }

    @Test func theSettingIsOnUnlessSwitchedOff() {
        let defaults = UserDefaults(suiteName: "NodeColouringTests.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        #expect(settings.coloursQueryNodes)
        settings.coloursQueryNodes = false
        #expect(!AppSettings(defaults: defaults).coloursQueryNodes)
    }
}

/// The extended context (the inline paragraph and the window) colours the words of the match like the table does.
@MainActor @Suite struct ExtendedContextNodeColouringTests {
    private func colours(_ text: NSAttributedString, of words: [String]) -> [NSColor?] {
        let ns = text.string as NSString
        return words.map { word in
            let range = ns.range(of: word)
            return text.attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? NSColor
        }
    }

    @Test func eachNodeWordTakesItsColourAndAGapWordIsPlain() {
        let text = KWICCellView.styledMatch("eats and fish", nodes: [0, nil, 1])
        #expect(colours(text, of: ["eats", "and", "fish"]) == [NodeColors.color(at: 0), .labelColor, NodeColors.color(at: 1)])
    }

    @Test func withoutNodesTheWholeMatchHasTheMatchColour() {
        let text = KWICCellView.styledMatch("eats and fish", nodes: [])
        #expect(colours(text, of: ["eats", "fish"]) == [AppSettings.shared.matchColor, AppSettings.shared.matchColor])
    }

    @Test func theParagraphCarriesTheNodeColoursToo() {
        let paragraph = KWICCellView.extendedContextParagraph(
            before: "the", match: "cat eats", after: "fish", matchNodes: [1, 0])
        #expect(colours(paragraph, of: ["cat", "eats"]) == [NodeColors.color(at: 1), NodeColors.color(at: 0)])
        #expect(colours(paragraph, of: ["the", "fish"]) == [.labelColor, .labelColor])
    }
}
