import Foundation
import Testing

@testable import Korpora

/// The arcs layout of docs/trees.md: words in a line, arcs stacked by what they span, ends spread on a word.
struct DependencyArcsLayoutTests {
    private func level(_ layout: DependencyArcsLayout, _ dependent: Int) -> Int? {
        layout.arcs.first { $0.dependent == dependent }?.level
    }

    @Test func wordsStandInALineWithAGapBetween() {
        let layout = DependencyArcsLayout(widths: [10, 20, 30], heads: [1, nil, 1], gap: 12)
        #expect(layout.wordX == [0, 22, 54])
        #expect(layout.width == 84)
        #expect(DependencyArcsLayout(widths: [], heads: []).width == 0)
    }

    @Test func arcsBetweenNeighboursShareTheLowestLevel() {
        // the cat eats fish
        let layout = DependencyArcsLayout(widths: [20, 20, 30, 25], heads: [1, 2, nil, 2])
        #expect(layout.arcs.map(\.level) == [1, 1, 1])
        #expect(layout.maxLevel == 1)
        #expect(layout.roots.map(\.index) == [2])
    }

    @Test func aLongerArcGoesOverTheShorterOnesItSpans() {
        // a big cat: "a" -> "cat" spans "big" -> "cat"
        let layout = DependencyArcsLayout(widths: [10, 20, 20], heads: [2, 2, nil])
        #expect(level(layout, 1) == 1)
        #expect(level(layout, 0) == 2)
        #expect(layout.maxLevel == 2)
    }

    @Test func crossingArcsGetDifferentHeights() {
        // A hearing is scheduled on the issue today: issue -> hearing crosses today -> scheduled.
        let layout = DependencyArcsLayout(widths: Array(repeating: 30, count: 8), heads: [1, 3, 3, nil, 6, 6, 1, 3])
        let issue = level(layout, 6), today = level(layout, 7)
        #expect(issue != nil && today != nil && issue != today)
        #expect(level(layout, 0) == 1 && level(layout, 2) == 1 && level(layout, 5) == 1)
        #expect(level(layout, 1) == 2 && level(layout, 4) == 2)
        #expect(today == 3 && issue == 4)
        #expect(layout.maxLevel == 4)
    }

    @Test func endsOnOneWordAreSpreadAroundTheRootArrow() {
        // the cat eats fish: on "eats", the arc from "cat" ends left of the root arrow, the one to "fish" right of it.
        let layout = DependencyArcsLayout(widths: [20, 20, 40, 20], heads: [1, 2, nil, 2])
        let centre = layout.wordX[2] + 20
        #expect(layout.roots.first?.x == centre)
        let toCat = try! #require(layout.arcs.first { $0.dependent == 1 })
        let toFish = try! #require(layout.arcs.first { $0.dependent == 3 })
        #expect(toCat.headX < centre && toFish.headX > centre)
        #expect(toCat.headX >= layout.wordX[2] && toFish.headX <= layout.wordX[2] + 40, "within the word")
        // A word with one end and no root arrow: its centre.
        #expect(toFish.dependentX == layout.wordX[3] + 10)
    }

    @Test func theLongerArcEndsNearerTheMiddleSoItDoesNotCrossTheShorter() {
        // a big cat: on "cat", the arc from "a" (longer, higher) ends right of the one from "big", nearer the middle;
        // left of it, it would rise through the top of the arc from "big".
        let layout = DependencyArcsLayout(widths: [10, 20, 40], heads: [2, 2, nil])
        let fromA = try! #require(layout.arcs.first { $0.dependent == 0 })
        let fromBig = try! #require(layout.arcs.first { $0.dependent == 1 })
        #expect(fromA.headX > fromBig.headX)
        #expect(fromA.headX < layout.wordX[2] + 20, "left of the root's arrow")
        // The same to the right: the cat eats fish today, "eats" -> "today" nearer the middle than "eats" -> "fish".
        let right = DependencyArcsLayout(widths: [20, 20, 40, 20, 30], heads: [1, 2, nil, 2, 2])
        let toFish = try! #require(right.arcs.first { $0.dependent == 3 })
        let toToday = try! #require(right.arcs.first { $0.dependent == 4 })
        #expect(toToday.headX < toFish.headX)
        #expect(toToday.headX > right.wordX[2] + 20)
    }

    @Test func aForestHasAnArrowForEachRoot() {
        let layout = DependencyArcsLayout(widths: [10, 10, 10], heads: [nil, 0, nil])
        #expect(layout.roots.map(\.index) == [0, 2])
        #expect(layout.arcs.count == 1)
    }
}
