import Foundation
import KorporaEngine
import Testing

@testable import Korpora

/// The Tree style's layout (docs/trees.md, js-treex-view's order-preserving tree): rows by depth, x never going back.
struct DependencyTreeLayoutTests {
    @Test func rowsAreDepthsAndAsTallAsTheirTallestNode() {
        // the cat sleeps: depths 2, 1, 0.
        let layout = DependencyTreeLayout(widths: [20, 20, 40], heights: [30, 40, 30], depths: [2, 1, 0], ySkip: 10)
        #expect(layout.rowY == [0, 40, 90])
        #expect(layout.y == [90, 40, 0])
        #expect(layout.height == 120)
    }

    @Test func xFollowsTheSentenceAndNodesInARowDoNotOverlap() {
        // Two words in one row, one in another between them.
        let layout = DependencyTreeLayout(widths: [50, 50, 50], heights: [10, 10, 10], depths: [1, 0, 1], xSkip: 10)
        #expect(layout.x[0] == 0)
        #expect(layout.x[1] == 10, "another row: only a step on")
        #expect(layout.x[2] == 60, "same row as the first: after it")
        #expect(layout.x == layout.x.sorted(), "never back")
        #expect(layout.width == 110)
        #expect(layout.centreX(1) == 35)
    }

    @Test func nothingToLayOut() {
        let layout = DependencyTreeLayout(widths: [], heights: [], depths: [])
        #expect(layout.width == 0 && layout.height == 0)
    }

    @MainActor @Test func theViewIsAsTallAsTheTreeIsDeep() {
        func tree(_ heads: [Int?]) -> SentenceTree {
            SentenceTree(tokens: heads.indices.map { .init(form: "w\($0)", attributes: ["deprel": "dep"], head: heads[$0]) })
        }
        let view = SentenceTreeView()
        view.trees = [tree([1, nil])]
        let shallow = view.intrinsicContentSize
        view.trees = [tree([1, 2, nil])]
        #expect(view.intrinsicContentSize.height > shallow.height)
        // A broken tree: its words in one row and the message.
        view.trees = [tree([1, 0])]
        #expect(view.intrinsicContentSize.height > shallow.height / 2)
    }
}
