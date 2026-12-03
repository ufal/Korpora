import Cocoa
import KorporaEngine
import Testing
@testable import Korpora

/// Settings > Trees: the arc style and the attributes under each word, which the drawings follow.
@MainActor @Suite(.serialized) struct TreesSettingsTests {
    private var tree: SentenceTree {
        SentenceTree(tokens: [
            .init(form: "the", attributes: ["deprel": "det", "upos": "DET", "lemma": "the"], head: 1),
            .init(form: "cats", attributes: ["deprel": "root", "upos": "NOUN", "lemma": "cat"]),
        ])
    }

    @Test func theAttributesUnderEachWordAreSetInTheirFields() {
        let saved = (AppSettings.shared.arcWordLabels, AppSettings.shared.treeNodeLabels)
        defer { (AppSettings.shared.arcWordLabels, AppSettings.shared.treeNodeLabels) = saved }
        let controller = TreesSettingsViewController()
        _ = controller.view
        controller.arcLabelsField.stringValue = "upos, lemma lemma"
        controller.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification,
                                                         object: controller.arcLabelsField))
        #expect(AppSettings.shared.arcWordLabels == ["upos", "lemma"])
        #expect(controller.arcLabelsField.stringValue == "upos, lemma")
        controller.treeLabelsField.stringValue = ""
        controller.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification,
                                                         object: controller.treeLabelsField))
        #expect(AppSettings.shared.treeNodeLabels.isEmpty)
    }

    @Test func moreLinesUnderTheWordsMakeTheDrawingsTaller() {
        let saved = (AppSettings.shared.arcWordLabels, AppSettings.shared.treeNodeLabels)
        defer { (AppSettings.shared.arcWordLabels, AppSettings.shared.treeNodeLabels) = saved }
        AppSettings.shared.arcWordLabels = ["upos"]
        AppSettings.shared.treeNodeLabels = ["deprel"]
        let arcs = SentenceArcsView()
        arcs.trees = [tree]
        let tree = SentenceTreeView()
        tree.trees = [self.tree]
        let before = (arcs.intrinsicContentSize.height, tree.intrinsicContentSize.height)
        // A view follows the setting as it changes.
        AppSettings.shared.arcWordLabels = ["upos", "lemma"]
        AppSettings.shared.treeNodeLabels = ["deprel", "upos"]
        #expect(arcs.intrinsicContentSize.height > before.0)
        #expect(tree.intrinsicContentSize.height > before.1)
        #expect(SentenceArcsView.value(of: "deprel", for: self.tree.tokens[0]) == "det")
        #expect(SentenceArcsView.value(of: "lemma", for: self.tree.tokens[1]) == "cat")
    }

    @Test func everyStyleDraws() throws {
        let saved = AppSettings.shared.arcStyle
        defer { AppSettings.shared.arcStyle = saved }
        let controller = TreesSettingsViewController()
        _ = controller.view
        for (index, style) in ArcStyle.allCases.enumerated() {
            controller.arcStyleControl.selectedSegment = index
            controller.arcStyleControl.sendAction(controller.arcStyleControl.action, to: controller.arcStyleControl.target)
            #expect(AppSettings.shared.arcStyle == style)
            let arcs = SentenceArcsView()
            arcs.trees = [tree]
            arcs.frame.size = arcs.intrinsicContentSize
            let image = try #require(arcs.bitmapImageRepForCachingDisplay(in: arcs.bounds))
            arcs.cacheDisplay(in: arcs.bounds, to: image)
        }
    }
}
