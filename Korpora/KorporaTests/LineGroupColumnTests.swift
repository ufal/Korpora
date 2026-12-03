import Cocoa
import KorporaEngine
import Testing
@testable import Korpora

/// The line-group column of a concordance window, against a tiny real corpus (skipped without a pando build).
@MainActor @Suite(.serialized) final class LineGroupColumnTests {
    private let box: TestPando.Sandbox
    private let engine: PandoEngine?
    private static let corpus = "korporagroups"
    static var corpusName: String { corpus }
    func groupEngine() async throws -> PandoEngine? { engine }
    func findTable(in view: NSView) -> SortableTableView? { tables(in: view).first }
    func settle(_ document: ConcordanceDocument) async { await waitUntilDone(document) }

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

    private func waitUntilDone(_ document: ConcordanceDocument) async {
        for _ in 0..<2500 where document.isSearching { try? await Task.sleep(for: .milliseconds(2)) }
        // The in-place line-group update runs as a task of its own, not a search: wait for it, not a fixed time.
        await document.replayFinished()
        try? await Task.sleep(for: .milliseconds(50))
    }

    @Test func aLineGroupShowsItsColourAndNumberInTheColumn() async throws {
        guard let engine else { return }
        let document = ConcordanceDocument()
        document.engine = engine
        document.corpusName = Self.corpus
        document.historyDefaults = UserDefaults(suiteName: "LineGroupColumnTests-\(UUID().uuidString)")!
        let controller = ConcordanceWindowController(document: document)
        let window = try #require(controller.window)
        window.setContentSize(NSSize(width: 900, height: 500))
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let content = try #require(window.contentView)
        let table = try #require(tables(in: content).first)

        document.runQuery(#"[upos="NOUN"]"#)
        await waitUntilDone(document)
        let group = try #require(table.tableColumn(withIdentifier: .init("group")))
        #expect(group.isHidden, "no line groups yet: no column")

        // As in use: a selection on the lines, and a metadata column showing.
        table.selectRowIndexes([0, 1], byExtendingSelection: false)
        document.setStructuralAttributeDisplay("text.treebank")
        await waitUntilDone(document)
        document.performSetLineGroups([0], group: 2)
        await waitUntilDone(document)
        window.layoutIfNeeded()
        #expect(!group.isHidden)
        let index = table.column(withIdentifier: .init("group"))
        let cell = try #require(table.view(atColumn: index, row: 0, makeIfNecessary: true) as? KWICCellView)
        #expect(cell.textField?.stringValue == "2")
        #expect(cell.layer?.backgroundColor != nil, "the badge colour")
        let other = try #require(table.view(atColumn: index, row: 1, makeIfNecessary: true) as? KWICCellView)
        #expect(other.textField?.stringValue == "")
        #expect(group.width >= 32, "the column has its width: \(group.width)")

        // What is drawn: the badge's colour inside the cell of row 0, not in that of row 1.
        func pixel(row: Int) -> NSColor? {
            let rect = table.frameOfCell(atColumn: index, row: row)
            guard let bitmap = table.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
            table.cacheDisplay(in: rect, to: bitmap)
            return bitmap.colorAt(x: 3, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.sRGB)
        }
        let badge = try #require(pixel(row: 0)), plain = try #require(pixel(row: 1))
        // Group 2 is the second colour of the palette (orange): red high, blue low.
        #expect(badge.redComponent > 0.8 && badge.blueComponent < 0.4, "badge \(badge) vs plain \(plain), column frame \(table.frameOfCell(atColumn: index, row: 0))")
    }
}

extension LineGroupColumnTests {
    /// A result bigger than the number of hits loaded in memory (pando pages it): a line group still shows.
    @Test func aLineGroupShowsInAResultLargerThanTheLoadLimit() async throws {
        guard let engine = try await groupEngine() ?? nil else { return }
        let saved = AppSettings.shared.maxConcordanceLines
        AppSettings.shared.maxConcordanceLines = 3
        defer { AppSettings.shared.maxConcordanceLines = saved }
        let document = ConcordanceDocument()
        document.engine = engine
        document.corpusName = Self.corpusName
        document.historyDefaults = UserDefaults(suiteName: "LineGroupColumnTests-\(UUID().uuidString)")!
        let controller = ConcordanceWindowController(document: document)
        let window = try #require(controller.window)
        window.setContentSize(NSSize(width: 900, height: 500))
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let content = try #require(window.contentView)
        let table = try #require(findTable(in: content))

        document.runQuery("[]")
        await settle(document)
        document.performSetLineGroups([0], group: 2)
        await settle(document)
        window.layoutIfNeeded()
        let index = table.column(withIdentifier: .init("group"))
        let cell = try #require(table.view(atColumn: index, row: 0, makeIfNecessary: true) as? KWICCellView)
        #expect(cell.textField?.stringValue == "2", "status: \(document.status)")
    }
}

extension LineGroupColumnTests {
    func plainDocument(_ engine: PandoEngine) -> ConcordanceDocument {
        let document = ConcordanceDocument()
        document.engine = engine
        document.corpusName = Self.corpusName
        document.historyDefaults = UserDefaults(suiteName: "LineGroupColumnTests-\(UUID().uuidString)")!
        return document
    }

    /// A line group is a mark on the result in hand: no new search (it used to replay the whole chain).
    @Test func assigningALineGroupDoesNotSearchAgain() async throws {
        guard let engine = try await groupEngine() ?? nil else { return }
        let document = plainDocument(engine)
        document.runQuery(#"[upos="NOUN"]"#)
        await settle(document)
        var searched = false
        document.onResultsChanged = { _ in if document.isSearching { searched = true } }
        document.performSetLineGroups([1], group: 3)
        #expect(!document.isSearching, "no \"Searching\u{2026}\" state")
        await settle(document)
        #expect(!searched)
        #expect(document.rows[1].group == 3)
        #expect(document.rows[0].group == 0)
        #expect(document.hasLineGroups && document.operations.count == 1, "still part of the saved chain")
        // Undo and redo are in place too: the marks come back exactly, no search.
        document.undoManager?.undo()
        #expect(!document.isSearching)
        await settle(document)
        #expect(document.rows.map(\.group) == [0, 0])
        document.undoManager?.redo()
        #expect(!document.isSearching)
        await settle(document)
        #expect(document.rows.map(\.group) == [0, 3])
        #expect(!searched)
    }

    /// Clearing a group (Operations popover) and assigning over an earlier one: only the marks change, no search.
    @Test func clearingAndReassigningGroupsDoesNotSearchAgain() async throws {
        guard let engine = try await groupEngine() ?? nil else { return }
        let document = plainDocument(engine)
        document.runQuery(#"[upos="NOUN"]"#)
        await settle(document)
        var searched = false
        document.onResultsChanged = { _ in if document.isSearching { searched = true } }
        // Each step is one action of the user: its own undo group (one run-loop turn would join them).
        let undo = try #require(document.undoManager)
        undo.groupsByEvent = false
        func step(_ action: () -> Void) async {
            undo.beginUndoGrouping()
            action()
            undo.endUndoGrouping()
            #expect(!document.isSearching)
            await settle(document)
        }
        await step { document.performSetLineGroups([0], group: 1) }
        await step { document.performSetLineGroups([1], group: 2) }
        #expect(document.rows.map(\.group) == [1, 2])
        await step { document.performSetLineGroups([0], group: 2) }   // line 0 moves from group 1 to 2
        #expect(document.rows.map(\.group) == [2, 2])
        await step { document.performClearLineGroup(2) }
        // Line 1 had only group 2; line 0 goes back to the group 1 it had before.
        #expect(document.rows.map(\.group) == [1, 0])
        // Undoing the clear brings both marks back, undoing the reassignment gives line 0 its group 1 again.
        undo.undo()
        #expect(!document.isSearching)
        await settle(document)
        #expect(document.rows.map(\.group) == [2, 2])
        undo.undo()
        await settle(document)
        #expect(document.rows.map(\.group) == [1, 2])
        #expect(!searched)
    }

    /// After a descending sort the lines are shown in the reverse of the engine's order: the group goes to the
    /// line that was clicked, not to the one at the same place in the engine's order.
    @Test func theGroupGoesToTheClickedLineAfterADescendingSort() async throws {
        guard let engine = try await groupEngine() ?? nil else { return }
        let document = plainDocument(engine)
        document.runQuery(#"[upos="NOUN"]"#)
        await settle(document)
        document.performSort(SortCriteria(SortLevel(attribute: "form", anchor: .kwic)), descending: true)
        await settle(document)
        let shown = document.rows.map(\.line.kwic)
        #expect(shown == ["dog", "cat"], "\(shown)")
        document.performSetLineGroups([0], group: 4)
        await settle(document)
        #expect(document.rows.map(\.group) == [4, 0], "the first displayed line (dog) is the one in group 4")
    }
}

extension LineGroupColumnTests {
    /// A result bigger than what is held in memory: a group loads only the first hits; once the last group is gone,
    /// a replay gives the whole (paged) result back.
    @Test func undoingTheLastGroupOfABigResultRestoresTheWholeResult() async throws {
        guard let engine = try await groupEngine() ?? nil else { return }
        let saved = AppSettings.shared.maxConcordanceLines
        AppSettings.shared.maxConcordanceLines = 3
        defer { AppSettings.shared.maxConcordanceLines = saved }
        let document = plainDocument(engine)
        document.runQuery("[]")
        await settle(document)
        let whole = document.rowCount
        #expect(whole > 3)
        document.performSetLineGroups([0], group: 2)
        await settle(document)
        #expect(document.rowCount <= 3, "the first hits only, while a group exists: \(document.rowCount)")
        document.undoManager?.undo()
        await settle(document)
        #expect(document.rowCount == whole, "back to \(whole), now \(document.rowCount)")
    }
}
