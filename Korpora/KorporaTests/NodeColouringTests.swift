import AppKit
import Foundation
import Testing
import KorporaEngine
@testable import Korpora

/// docs/concordance-nodes.md: the words a query's tokens matched, in the colours of the frequency composer.
@Suite struct NodeColouringTests {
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
