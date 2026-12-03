import Cocoa
import KorporaEngine
import Testing
@testable import Korpora

/// The drawings' own colours and their tooltips (docs/trees.md).
@MainActor struct TreeColorsTests {
    @Test func aColourLikeTheHitsGivesWay() {
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            #expect(TreeColors.clear(.systemBlue, of: [.systemBlue]) != .systemBlue)
            #expect(TreeColors.clear(.systemBlue, of: [.systemRed]) == .systemBlue)
            let given = TreeColors.clear(TreeColors.defaultRelations, of: [TreeColors.defaultRelations, TreeColors.defaultEdges])
            #expect(TreeColors.distance(given, TreeColors.defaultRelations) >= 0.2)
            #expect(TreeColors.distance(given, TreeColors.defaultEdges) >= 0.2)
        }
    }

    @Test func theDefaultsKeepClearOfTheNodesAndTheMatch() {
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                for colour in [TreeColors.defaultRelations, TreeColors.defaultEdges, TreeColors.defaultNodes] {
                    for used in NodeColors.palette + [.systemRed] {
                        #expect(TreeColors.distance(colour, used) >= 0.2, "\(colour) against \(used) in \(name.rawValue)")
                    }
                }
            }
        }
    }

    @Test func tooltipsAreAskedOfTheViewItself() {
        let tree = SentenceTree(tokens: [
            .init(form: "the", attributes: ["deprel": "det", "lemma": "the"], head: 1),
            .init(form: "cat", attributes: ["deprel": "root"]),
        ])
        let arcs = SentenceArcsView()
        arcs.trees = [tree]
        let treeView = SentenceTreeView()
        treeView.trees = [tree]
        for (view, tips) in [(arcs as NSView, arcs.toolTips), (treeView, treeView.toolTips)] {
            #expect(tips.count == 2)
            let owner = view as! NSViewToolTipOwner
            let first = tips[0].rect
            let text = owner.view(view, stringForToolTip: 0, point: NSPoint(x: first.midX, y: first.midY), userData: nil)
            #expect(text.hasPrefix("the\nthe"), "\(text)")
        }
    }
}
