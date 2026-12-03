import Cocoa
import KorporaEngine
import Testing
@testable import Korpora

/// The dependency arcs as what an expanded concordance line shows (docs/trees.md, "Arcs as the line's expansion"):
/// the view's size, a broken tree shown as a message, and the line expanding in a real window.
@MainActor @Suite(.serialized) final class DependencyArcsExpansionTests {
    // MARK: The view

    private func tree(_ forms: [String], heads: [Int?], relations: [String]? = nil) -> SentenceTree {
        SentenceTree(tokens: forms.indices.map { index in
            SentenceTree.Token(form: forms[index], attributes: ["deprel": relations?[index] ?? "dep", "upos": "X"],
                               head: heads[index])
        })
    }

    @Test func aDeeperTreeIsTallerAndALongerOneWider() {
        let flat = tree(["the", "cat", "sleeps"], heads: [1, 2, nil])
        let deep = tree(["a", "big", "cat"], heads: [2, 2, nil])
        let view = SentenceArcsView()
        view.trees = [flat]
        let flatSize = view.intrinsicContentSize
        view.trees = [deep]
        #expect(view.intrinsicContentSize.height > flatSize.height, "two levels against one")
        view.trees = [flat, deep]
        #expect(view.intrinsicContentSize.width > flatSize.width, "two sentences side by side")
        #expect(SentenceArcsView.height(for: [deep], language: nil) == view.intrinsicContentSize.height)
    }

    @Test func aBrokenTreeIsShownAsItsWordsAndAMessage() throws {
        let broken = tree(["a", "b"], heads: [1, 0])
        #expect(!broken.isValid)
        let view = SentenceArcsView(frame: NSRect(x: 0, y: 0, width: 400, height: 100))
        view.trees = [broken]
        #expect(view.intrinsicContentSize.height > 30, "room for the message")
        // Draws without arcs or a root arrow for every word (it would try to without the check).
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
    }

    @Test func nothingToShowHasNoArcs() {
        let view = SentenceArcsView()
        view.trees = []
        #expect(view.intrinsicContentSize.width == 12)
    }

    // MARK: In a concordance window

    private let box: TestPando.Sandbox
    private let engine: PandoEngine?
    private static let corpus = "korporaarcs"

    private static let text = """
        # newdoc id = 1
        # sent_id = a
        1\tthe\tthe\tDET\t_\t_\t3\tdet\t_\t_
        2\tbig\tbig\tADJ\t_\t_\t3\tamod\t_\t_
        3\tcat\tcat\tNOUN\t_\t_\t4\tnsubj\t_\t_
        4\tsleeps\tsleep\tVERB\t_\t_\t0\troot\t_\t_

        # sent_id = b
        1\tthe\tthe\tDET\t_\t_\t3\tdet\t_\t_
        2\tsmall\tsmall\tADJ\t_\t_\t3\tamod\t_\t_
        3\tdog\tdog\tNOUN\t_\t_\t4\tnsubj\t_\t_
        4\tbarks\tbark\tVERB\t_\t_\t0\troot\t_\t_


        """

    init() async throws {
        box = try TestPando.Sandbox()
        engine = try await box.buildCorpus(Self.corpus, conllu: Self.text) ? TestPando.engine() : nil
    }

    private func tables(in view: NSView) -> [SortableTableView] {
        (view as? SortableTableView).map { [$0] } ?? view.subviews.flatMap { tables(in: $0) }
    }

    private func arcsViews(in view: NSView) -> [SentenceArcsView] {
        (view as? SentenceArcsView).map { [$0] } ?? view.subviews.flatMap { arcsViews(in: $0) }
    }

    private func buttons(in view: NSView) -> [NSButton] {
        (view as? NSButton).map { [$0] } ?? view.subviews.flatMap { buttons(in: $0) }
    }

    private func waitUntilDone(_ document: ConcordanceDocument) async {
        for _ in 0..<2500 where document.isSearching { try? await Task.sleep(for: .milliseconds(2)) }
        try? await Task.sleep(for: .milliseconds(200))
    }

    @Test func aLineExpandsToItsArcsBelowIt() async throws {
        guard let engine else { return }
        let saved = AppSettings.shared.lineExpansion
        AppSettings.shared.lineExpansion = .dependencyArcs
        defer { AppSettings.shared.lineExpansion = saved }

        let document = ConcordanceDocument()
        document.engine = engine
        document.corpusName = Self.corpus
        document.historyDefaults = UserDefaults(suiteName: "DependencyArcsExpansionTests-\(UUID().uuidString)")!
        let controller = ConcordanceWindowController(document: document)
        let window = try #require(controller.window)
        window.setContentSize(NSSize(width: 900, height: 500))
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let content = try #require(window.contentView)
        let table = try #require(tables(in: content).first)

        document.runQuery(#"[upos="NOUN"]"#)
        await waitUntilDone(document)
        #expect(document.hasDependencies)
        let disclosure = try #require(table.tableColumn(withIdentifier: .init("disclosure")))
        #expect(!disclosure.isHidden, "the triangle opens the arcs")

        let index = table.column(withIdentifier: .init("disclosure"))
        let cell = try #require(table.view(atColumn: index, row: 0, makeIfNecessary: true))
        let triangle = try #require(buttons(in: cell).first)
        triangle.performClick(nil)
        try? await Task.sleep(for: .milliseconds(300))
        window.layoutIfNeeded()

        #expect(table.rect(ofRow: 0).height > table.rowHeight + 20, "the row grew for its arcs")
        #expect(table.rect(ofRow: 1).height == table.rowHeight)
        let rowView = try #require(table.rowView(atRow: 0, makeIfNecessary: false))
        let arcs = try #require(arcsViews(in: rowView).first)
        #expect(arcs.trees.first?.tokens.map(\.form) == ["the", "big", "cat", "sleeps"])
        #expect(arcs.trees.first?.tokens.map(\.head) == [2, 2, 3, nil])
        // The tree's middle under the Match column's middle.
        rowView.layoutSubtreeIfNeeded()
        let match = table.rect(ofColumn: table.column(withIdentifier: .init("kwic")))
        let arcsMiddle = arcs.convert(NSPoint(x: arcs.bounds.midX, y: 0), to: table).x
        #expect(abs(arcsMiddle - match.midX) < 1, "centred: \(arcsMiddle) against \(match.midX)")
        // The line is still there, above the arcs.
        let kwic = table.column(withIdentifier: .init("kwic"))
        let line = try #require(table.view(atColumn: kwic, row: 0, makeIfNecessary: true))
        #expect(line.subviews.contains { $0 is KWICCellView }, "the match cell, held at the top")

        // Again: closed.
        let againCell = try #require(table.view(atColumn: index, row: 0, makeIfNecessary: true))
        let again = try #require(buttons(in: againCell).first)
        again.performClick(nil)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(table.rect(ofRow: 0).height == table.rowHeight)
        #expect(arcsViews(in: rowView).isEmpty)
    }

    @Test func withTheExtendedContextChosenTheTriangleStaysAsItWas() async throws {
        guard let engine else { return }
        let saved = (AppSettings.shared.lineExpansion, AppSettings.shared.allowMultipleExtendedContexts)
        AppSettings.shared.lineExpansion = .extendedContext
        AppSettings.shared.allowMultipleExtendedContexts = false
        defer {
            AppSettings.shared.lineExpansion = saved.0
            AppSettings.shared.allowMultipleExtendedContexts = saved.1
        }
        let document = ConcordanceDocument()
        document.engine = engine
        document.corpusName = Self.corpus
        document.historyDefaults = UserDefaults(suiteName: "DependencyArcsExpansionTests-\(UUID().uuidString)")!
        let controller = ConcordanceWindowController(document: document)
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let content = try #require(window.contentView)
        let table = try #require(tables(in: content).first)
        document.runQuery(#"[upos="NOUN"]"#)
        await waitUntilDone(document)
        let disclosure = try #require(table.tableColumn(withIdentifier: .init("disclosure")))
        #expect(disclosure.isHidden)
    }

    @Test func viewShowTreeOpensTheSelectedLinesTree() async throws {
        guard let engine else { return }
        let document = ConcordanceDocument()
        document.engine = engine
        document.corpusName = Self.corpus
        document.historyDefaults = UserDefaults(suiteName: "DependencyArcsExpansionTests-\(UUID().uuidString)")!
        let controller = ConcordanceWindowController(document: document)
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let viewController = try #require(window.contentViewController as? ConcordanceViewController)
        let content = try #require(window.contentView)
        let table = try #require(tables(in: content).first)
        document.runQuery(#"[upos="NOUN"]"#)
        await waitUntilDone(document)

        let item = NSMenuItem(title: "Show Tree", action: #selector(ConcordanceViewController.showTree(_:)), keyEquivalent: "")
        #expect(!viewController.validateMenuItem(item), "no line selected")
        table.selectRowIndexes([1], byExtendingSelection: false)
        #expect(viewController.validateMenuItem(item))
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        viewController.showTree(nil)
        var opened: ExtendedContextDetailViewController?
        for _ in 0..<200 where opened?.trees == nil {
            try? await Task.sleep(for: .milliseconds(10))
            opened = NSApp.windows.filter { !before.contains(ObjectIdentifier($0)) }
                .compactMap { $0.contentViewController as? ExtendedContextDetailViewController }.first
        }
        let detail = try #require(opened)
        defer { detail.view.window?.orderOut(nil) }
        #expect(detail.display == .tree)
        #expect(detail.treeView.trees.first?.tokens.map(\.form) == ["the", "small", "dog", "barks"], "the second line's")
    }
}
