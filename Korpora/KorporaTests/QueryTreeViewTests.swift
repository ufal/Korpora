import AppKit
import Foundation
import Testing
import KorporaEngine
@testable import Korpora

/// Step 6 of docs/trees.md: a dependency query drawn as a tree, in the composer sheets, the frequency results and under
/// the concordance's query field.
@MainActor @Suite(.serialized) struct QueryTreeViewTests {
    private let query = #"v:[upos="VERB"] > s:[deprel="nsubj"] ~ o:[deprel="obj"]"#

    private func view(_ query: String) -> QueryTreeView {
        let view = QueryTreeView()
        view.tree = QueryTree(query)
        view.setFrameSize(view.intrinsicContentSize)
        return view
    }

    @Test func theHeadStandsAboveItsDependentsInQueryOrder() throws {
        let tree = view(query)
        let v = try #require(tree.rect(ofNode: 0)), s = try #require(tree.rect(ofNode: 1)), o = try #require(tree.rect(ofNode: 2))
        #expect(v.maxY < s.minY && v.maxY < o.minY)
        #expect(s.maxX < o.minX, "the subject left of the object, as in the query")
        #expect(abs(s.minY - o.minY) < 0.5, "one row")
        #expect(tree.intrinsicContentSize.width > o.maxX && tree.intrinsicContentSize.height > o.maxY)
    }

    @Test func itSpreadsOutToTheWidthThereIsWithinLimits() throws {
        let tree = view(query)
        let natural = tree.intrinsicContentSize
        let s = try #require(tree.rect(ofNode: 1)), o = try #require(tree.rect(ofNode: 2))
        tree.fittingWidth = natural.width * 1.5
        #expect(abs(tree.intrinsicContentSize.width - (natural.width * 1.5 - 2)) < 2, "as wide as there is")
        #expect(tree.intrinsicContentSize.height == natural.height, "no taller")
        let wide = try #require(tree.rect(ofNode: 2)).minX - (try #require(tree.rect(ofNode: 1))).maxX
        #expect(wide > o.minX - s.maxX)
        tree.fittingWidth = 5000
        #expect(tree.intrinsicContentSize.width < natural.width * QueryTreeView.maximumStretch + 20, "no extremes")
        tree.fittingWidth = 10
        #expect(tree.intrinsicContentSize == natural, "never narrower than it is")
    }

    @Test func notADependencyQueryDrawsNothing() {
        #expect(view(#"[upos="ADJ"] [upos="NOUN"]"#).intrinsicContentSize.height < 20)
        #expect(view(#"[upos="ADJ"] [upos="NOUN"]"#).rect(ofNode: 0) == nil)
    }

    @Test func anUnnamedHeadIsDrawnBeforeItsDependents() throws {
        let tree = view(#"s:[deprel="nsubj"] ~ o:[deprel="obj"]"#)
        let s = try #require(tree.rect(ofNode: 0)), o = try #require(tree.rect(ofNode: 1))
        #expect(abs(s.minY - o.minY) < 0.5 && s.minY > 30, "both under the head")
    }

    @Test func aClickPicksAPickableNodeOnly() throws {
        let tree = view(#"v:[upos="VERB"] !> o:[deprel="obj"] < x:[]"#)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: tree.frame.size), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.contentView = tree
        var picked: [Int] = []
        tree.onPick = { node, _ in picked.append(node) }
        func click(_ node: Int) throws {
            let box = try #require(tree.rect(ofNode: node))
            let point = tree.convert(NSPoint(x: box.midX, y: box.midY), to: nil)
            tree.mouseDown(with: try #require(NSEvent.mouseEvent(
                with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        // o is tied to x, so pando leaves out v (o without v as its head): v can't be picked, o can.
        try click(0)
        try click(1)
        #expect(picked == [1])
    }

    /// An edge lies on the line between the two badge centres, starting under the head's text.
    @Test func anEdgePointsAtBothCentres() {
        let head = NSPoint(x: 100, y: 10), dependent = NSPoint(x: 300, y: 110)
        let (start, end) = QueryTreeView.visibleSegment(from: head, to: dependent, below: 50, radius: 8)
        #expect(start.y == 50)
        #expect(abs((start.x - head.x) / (start.y - head.y) - 2) < 0.0001, "on the line: slope 200/100")
        #expect(abs((end.x - head.x) / (end.y - head.y) - 2) < 0.0001)
        #expect(abs(((dependent.x - end.x) * (dependent.x - end.x) + (dependent.y - end.y) * (dependent.y - end.y)).squareRoot() - 8) < 0.0001)
    }

    @Test func notesMakeANodeTaller() throws {
        let plain = view(query)
        let noted = view(query)
        noted.notes = [2: "lemma, upos"]
        #expect(try #require(noted.rect(ofNode: 2)).height > (try #require(plain.rect(ofNode: 2))).height)
    }

    @Test func theNegatedEdgeSaysWhichEndIsLeftOut() {
        let dependent = TreeDrawingExport.svg(view(#"[upos="VERB"] !> [deprel="obj"]"#), title: "q")
        #expect(dependent.contains(">without</tspan>"))
        let head = TreeDrawingExport.svg(view(#"[upos="VERB"] !> [deprel="obj"] > [deprel="advmod"]"#), title: "q")
        #expect(head.contains(">not its head</tspan>") && !head.contains(">without</tspan>"))
    }

    @Test func itExportsAsSVG() throws {
        let svg = TreeDrawingExport.svg(view(#"v:[upos="VERB"] >> n:[upos="NOUN"]"#), title: "q")
        #expect(svg.contains(">descendant</tspan>") && svg.contains(">upos=VERB</tspan>") && svg.contains(">v</tspan>"))
        _ = try XMLDocument(xmlString: svg)
    }

    // MARK: Where it is shown

    private let info = CorpusInfo(name: "c", sizeTokens: 100, attributes: ["form", "lemma", "upos"], structures: [])
    private let hit = HitNodes(
        words: ["the", "cat", "eats", "fish", "."], matchRange: 1..<3,
        tokens: [.init(wordIndex: 2, attributes: ["lemma": "eat"]), .init(wordIndex: 1, attributes: ["lemma": "cat"])])

    @Test func theFrequencySheetShowsItWithWhatIsCounted() async throws {
        let c = FrequencyComposerController()
        c.query = #"[upos="VERB"] > [deprel="nsubj"]"#
        c.hitCount = 1
        c.infoProvider = { [info] in info }
        c.hitProvider = { [hit] _, _ in hit }
        _ = c.view
        for _ in 0..<500 where !c.hasLoaded { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(!c.queryTreeBox.isHidden)
        #expect(c.queryTree.notes == [0: "form"], "the first line, made for the user")
        #expect(c.queryTree.selectedNodes == [0])
        c.pick(node: "b", attribute: "lemma")
        #expect(c.queryTree.notes == [0: "form", 1: "lemma"])
        c.view.layoutSubtreeIfNeeded()
        #expect(c.queryTreeBox.frame.height >= c.queryTree.intrinsicContentSize.height, "the frame follows the notes")

        let plain = FrequencyComposerController()
        plain.query = #"[upos="ADJ"] [upos="NOUN"]"#
        plain.infoProvider = { [info] in info }
        _ = plain.view
        #expect(plain.queryTreeBox.isHidden)
    }

    @Test func theCollocationSheetPicksTheAnchorInTheTree() async throws {
        let c = CollocationComposerController()
        c.query = #"[upos="VERB"] > [deprel="obj"]"#
        c.hitCount = 1
        c.infoProvider = { [info] in info }
        c.hitProvider = { [hit] _, _ in hit }
        _ = c.view
        for _ in 0..<500 where !c.hasLoaded { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(!c.queryTreeBox.isHidden)
        let box = try #require(c.queryTree.rect(ofNode: 1))
        c.queryTree.onPick?(1, box)
        #expect(c.queryTree.selectedNodes == [1], "the anchor, drawn stronger")
    }

    @Test func theFrequencyResultsShowTheQueryTree() throws {
        let table = FrequencyTable(
            fields: [FrequencyField(node: "a", attribute: "lemma"), FrequencyField(node: "b", attribute: "lemma")],
            rows: [FrequencyRow(values: ["eat", "cat"], count: 3, percent: 100)], totalMatches: 3)
        let nodes = QueryNodes(#"[upos="VERB"] > [deprel="nsubj"]"#)
        let controller = FrequencyWindowController(table: table, sortKeys: [], nodes: nodes)
        let content = try #require(controller.window?.contentViewController as? FrequencyViewController)
        _ = content.view
        let tree = try #require(content.queryTree)
        #expect(tree.notes == [0: "lemma", 1: "lemma"])
        let plain = FrequencyWindowController(table: table, sortKeys: [], nodes: QueryNodes(#"[upos="NOUN"]"#))
        #expect((plain.window?.contentViewController as? FrequencyViewController)?.queryTree == nil)
    }

    @Test func theQueryFieldDrawsItAsItIsTyped() throws {
        let settings = AppSettings.shared
        let saved = settings.showsQueryTree
        defer { settings.showsQueryTree = saved }
        settings.showsQueryTree = true
        let controller = ConcordanceViewController(document: ConcordanceDocument())
        _ = controller.view
        #expect(controller.queryTreeBox.isHidden)
        controller.queryField.text = #"[upos="VERB"] > [deprel="obj"]"#
        #expect(!controller.queryTreeBox.isHidden)
        #expect(controller.queryTreeView.tree?.edges.count == 1)
        controller.view.layoutSubtreeIfNeeded()
        #expect(controller.queryTreeBox.frame.height > 30)
        // View > Show Query Tree off: gone, and the menu item says so.
        let item = NSMenuItem(title: "Show Query Tree", action: #selector(ConcordanceViewController.toggleQueryTree(_:)),
                              keyEquivalent: "")
        #expect(controller.validateMenuItem(item) && item.state == .on)
        controller.toggleQueryTree(nil)
        #expect(controller.queryTreeBox.isHidden)
        #expect(controller.validateMenuItem(item) && item.state == .off)
        controller.view.layoutSubtreeIfNeeded()
        #expect(controller.queryTreeBox.frame.height == 0)
        settings.showsQueryTree = true
        controller.queryField.text = #"[upos="NOUN"]"#
        #expect(controller.queryTreeBox.isHidden)
    }
}
