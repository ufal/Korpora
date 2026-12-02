import Cocoa
import KorporaEngine
import Testing
@testable import Korpora

/// The parts of File > Export… that need more than one piece at a time: the streaming compressor over many pieces,
/// a concordance's rows as workbook cells, the line-limit question, and a whole concordance export (CSV and
/// workbook) from a real corpus (skipped without a pando build).
@MainActor @Suite(.serialized) final class ExportCoverageTests {
    private let box: TestPando.Sandbox
    private let engine: PandoEngine?
    private static let corpus = "korporaexport"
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

    // MARK: Pieces

    @Test func theDeflaterHandlesMoreThanItsBufferInManyPieces() throws {
        // Incompressible bytes, more than the 64 KB output buffer, fed in uneven pieces, then text that compresses well.
        var generator = SystemRandomNumberGenerator()
        let random = Data((0..<300_000).map { _ in UInt8.random(in: 0...255, using: &generator) })
        let text = Data(String(repeating: "<row r=\"1\"><c t=\"inlineStr\"><is><t>cat</t></is></c></row>", count: 20_000).utf8)
        for input in [random, text] {
            let deflater = Deflater()
            var output = Data()
            var start = 0
            for size in [1, 7_000, 70_000, 150_000, 1_000_000] where start < input.count {
                let end = min(start + size, input.count)
                output += deflater.process(input[start..<end])
                start = end
            }
            output += deflater.finish()
            let back = try (output as NSData).decompressed(using: .zlib) as Data
            #expect(back == input)
        }
        #expect(Deflater.deflate(text).count < text.count / 20, "markup compresses")
        #expect(try (Deflater.deflate(Data()) as NSData).decompressed(using: .zlib).length == 0)
    }

    @Test func concordanceRowsAsWorkbookCells() {
        let line = KWICLine(leftTokens: [KWICToken(word: "the", secondaryAttributes: ["upos": "DET"])],
                            kwicTokens: [KWICToken(word: "cat", secondaryAttributes: ["upos": "NOUN"])],
                            rightTokens: [], position: 0)
        let row = ConcordanceRow(id: 0, line: line, group: 2)
        #expect(ConcordanceExporter.headerCells == [.text("Group"), .text("Left"), .text("Match"), .text("Right")])
        #expect(ConcordanceExporter.cells(for: [row]) == [[.number(2), .text("the"), .text("cat"), .text("")]])
        #expect(ConcordanceExporter.cells(for: [row], inlineAttributes: ["upos"])
                == [[.number(2), .text("the[DET]"), .text("cat[NOUN]"), .text("")]])
    }

    /// "the big" | "cat sleeps" (cat node 0, sleeps node 1) | "here", each word with its upos and lemma.
    private var styledRow: ConcordanceRow {
        func token(_ word: String, _ upos: String, node: Int? = nil) -> KWICToken {
            KWICToken(word: word, secondaryAttributes: ["upos": upos, "lemma": word], node: node)
        }
        let line = KWICLine(leftTokens: [token("the", "DET"), token("big", "ADJ")],
                            kwicTokens: [token("cat", "NOUN", node: 0), token("sleeps", "VERB", node: 1)],
                            rightTokens: [token("here", "ADV")], position: 0)
        return ConcordanceRow(id: 0, line: line, group: 0)
    }

    @Test func eachPartExportsTheAttributesItShows() {
        // Attributes on the match only: the context's own list is empty.
        let matchOnly = AttributeDisplay(match: .init(inline: ["upos"]), context: .init())
        let text = ConcordanceExporter.export(rows: [styledRow], format: .tabSeparated, display: matchOnly)
        #expect(text.components(separatedBy: "\r\n")[1] == "0\tthe big\tcat[NOUN] sleeps[VERB]\there")
        // The context follows the match when it has no list of its own; a query token's own list wins in the match.
        let following = AttributeDisplay(match: .init(inline: ["upos"]), nodes: [1: .init(inline: ["lemma"])])
        let both = ConcordanceExporter.export(rows: [styledRow], format: .tabSeparated, display: following)
        #expect(both.components(separatedBy: "\r\n")[1] == "0\tthe[DET] big[ADJ]\tcat[NOUN] sleeps[sleeps]\there[ADV]")
        #expect(ConcordanceExporter.export(rows: [styledRow], format: .tabSeparated, display: nil)
            .components(separatedBy: "\r\n")[1] == "0\tthe big\tcat sleeps\there")
    }

    @Test func workbookCellsLookLikeTheTable() {
        let colours = ConcordanceExporter.Colours(match: "FF0000", attribute: "888888", nodes: nil)
        let matchOnly = AttributeDisplay(match: .init(inline: ["upos"]), context: .init())
        let cells = ConcordanceExporter.styledCells(for: [styledRow], display: matchOnly, colours: colours)[0]
        #expect(cells[1] == .text("the big"), "context without attributes is plain")
        #expect(cells[2] == .rich([.init("cat", bold: true, color: "FF0000"), .init("/NOUN", color: "888888"),
                                   .init(" "), .init("sleeps", bold: true, color: "FF0000"), .init("/VERB", color: "888888")]))
        #expect(cells[3] == .text("here"))
        // In node colours, each word of the match in its token's.
        let nodes = ConcordanceExporter.Colours(match: "FF0000", attribute: "888888", nodes: ["0000FF", "00FF00"])
        let coloured = ConcordanceExporter.styledCells(for: [styledRow], display: nil, colours: nodes)[0]
        #expect(coloured[2] == .rich([.init("cat", bold: true, color: "0000FF"), .init(" "),
                                      .init("sleeps", bold: true, color: "00FF00")]))
        // The context's own attributes, in the attribute colour.
        let contextOwn = AttributeDisplay(match: .init(), context: .init(inline: ["upos"]))
        let context = ConcordanceExporter.styledCells(for: [styledRow], display: contextOwn, colours: colours)[0]
        #expect(context[1] == .rich([.init("the"), .init("/DET", color: "888888"), .init(" big"), .init("/ADJ", color: "888888")]))
    }

    @Test func richCellsAndAlignmentInTheSheet() throws {
        let data = try XLSXWriter.data([XLSXWriter.Sheet(
            name: "Concordance",
            rows: [ConcordanceExporter.headerCells,
                   [.number(0), .text("the"), .rich([.init("cat", bold: true, color: "FF0000"), .init("/NOUN", color: "888888")]),
                    .text("")]],
            alignments: ConcordanceExporter.workbookAlignments)])
        let files = try AnalysisSourceTests.unzip(data)
        let sheet = try #require(files["xl/worksheets/sheet1.xml"])
        #expect(sheet.contains(#"<c r="B2" s="4" t="inlineStr"><is><t xml:space="preserve">the</t></is></c>"#), "left context aligned right")
        // Rich text goes through the shared strings: Numbers shows the runs of an inline string as plain text.
        #expect(sheet.contains(#"<c r="C2" s="3" t="s"><v>0</v></c>"#))
        let strings = try #require(files["xl/sharedStrings.xml"])
        #expect(strings.contains(#"<si><r><rPr><b/><sz val="12"/><color rgb="FFFF0000"/><rFont val="Calibri"/></rPr>"#))
        #expect(strings.contains(#"<color rgb="FF888888"/><rFont val="Calibri"/></rPr><t xml:space="preserve">/NOUN</t></r></si></sst>"#))
        #expect(files["[Content_Types].xml"]?.contains("/xl/sharedStrings.xml") == true)
        #expect(files["xl/_rels/workbook.xml.rels"]?.contains(#"Target="sharedStrings.xml""#) == true)
        #expect(sheet.contains(#"<c r="B1" s="1""#), "the headings are bold")
        #expect(files["xl/styles.xml"]?.contains(#"applyFont="1" applyAlignment="1"><alignment horizontal="center"/></xf>"#) == true,
                "and centred")
        // The Source sheet is labels and values: no headings.
        let source = try AnalysisSourceTests.unzip(XLSXWriter.data([TableExporter.sourceSheet([.init(label: "Corpus", value: "cats")])]))
        #expect(source["xl/worksheets/sheet1.xml"]?.contains(#"<c r="A1" t="inlineStr">"#) == true)
        #expect(files["xl/styles.xml"]?.contains(#"<alignment horizontal="right"/>"#) == true)
        // Without rich text there is no shared-string table.
        let plain = try AnalysisSourceTests.unzip(XLSXWriter.data([XLSXWriter.Sheet(name: "T", rows: [[.text("a")]])]))
        #expect(plain["xl/sharedStrings.xml"] == nil)
        #expect(plain["[Content_Types].xml"]?.contains("sharedStrings") == false)
        #expect(plain["xl/_rels/workbook.xml.rels"]?.contains("sharedStrings") == false)
    }

    @Test func coloursAreWrittenAsTheyLookInLightMode() {
        #expect(PassageExporter.hex(NSColor(srgbRed: 1, green: 0, blue: 0.5, alpha: 1)) == "FF0080")
        #expect(PassageExporter.hex(.labelColor).hasPrefix("0") || PassageExporter.hex(.labelColor).hasPrefix("1"),
                "label colour is dark, not white")
    }

    @Test func cancellingTheLineLimitQuestionPutsTheFormatBack() {
        let panel = NSSavePanel()
        let accessory = ExportAccessoryView(panel: panel, formats: ExportFormatOption.concordance, format: .tsv,
                                            includeSource: true, inlineAttributes: nil, lineCount: 2_000_000)
        var asked: [String] = []
        accessory.ask = { alert, answer in
            asked.append(alert.messageText)
            answer(.alertSecondButtonReturn)
        }
        accessory.formatPopUp.selectItem(at: 2)
        accessory.formatChanged(nil)
        #expect(asked.count == 1)
        #expect(accessory.format == .tsv, "Cancel: back to the format before")
        #expect(panel.allowedContentTypes == [.tabSeparatedText])
        #expect(accessory.lineLimit == nil)

        accessory.ask = { _, answer in answer(.alertFirstButtonReturn) }
        accessory.formatPopUp.selectItem(at: 2)
        accessory.formatChanged(nil)
        #expect(accessory.format == .xlsx)
        #expect(panel.allowedContentTypes.first?.preferredFilenameExtension == "xlsx")
        #expect(accessory.lineLimit == 1_048_575)

        // A format that holds them all doesn't ask.
        accessory.ask = { _, _ in Issue.record("asked for CSV") }
        accessory.formatPopUp.selectItem(at: 0)
        accessory.formatChanged(nil)
        #expect(accessory.format == .csv)
    }

    @Test func thePlainTextPassageHasItsSourceAboveIt() throws {
        let data = try PassageExporter.data(NSAttributedString(string: "a cat sleeps"), format: .plainText, title: "",
                                            source: [.init(label: "Corpus", value: "cats")], metadata: [])
        #expect(String(data: data, encoding: .utf8) == "Corpus: cats\n\na cat sleeps\n")
    }

    @Test func theCollocationSettingsAreSaid() {
        let spec = CollocationSpec(attribute: "lemma", leftWindow: -3, rightWindow: 2, anchor: "a")
        #expect(spec.sourceLines.map(\.label) == ["Collocates of", "Limits"])
        #expect(spec.sourceLines[0].value.hasPrefix("lemma, ") && spec.sourceLines[0].value.hasSuffix("window -3 to +2 around node a"))
    }

    // MARK: A whole concordance (needs pando)

    private func waitUntilDone(_ document: ConcordanceDocument) async {
        for _ in 0..<2500 where document.isSearching { try? await Task.sleep(for: .milliseconds(2)) }
        try? await Task.sleep(for: .milliseconds(200))
    }

    /// A concordance window over every token of the corpus (8 lines).
    private func concordance() async throws -> (ConcordanceDocument, ConcordanceWindowController, ConcordanceViewController)? {
        guard let engine else { return nil }
        let document = ConcordanceDocument()
        document.engine = engine
        document.corpusName = Self.corpus
        document.historyDefaults = UserDefaults(suiteName: "ExportCoverageTests-\(UUID().uuidString)")!
        let controller = ConcordanceWindowController(document: document)
        document.addWindowController(controller)
        let viewController = try #require(controller.window?.contentViewController as? ConcordanceViewController)
        document.runQuery("[]")
        await waitUntilDone(document)
        #expect(document.rowCount == 8)
        return (document, controller, viewController)
    }

    private func temporaryURL(_ ext: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("korpora-export-\(UUID().uuidString).\(ext)")
    }

    @Test func rowsCanBeReadUpToALimit() async throws {
        guard let (document, _, _) = try await concordance() else { return }
        defer { document.close() }
        var counts: [Int] = []
        try await document.forEachRow(chunkSize: 3, limit: 5) { counts.append($0.count) }
        #expect(counts == [3, 2])
        var all = 0
        try await document.forEachRow(chunkSize: 3) { all += $0.count }
        #expect(all == 8)
    }

    @Test func aConcordanceAsCSVHasItsSourceRowsAndEveryLine() async throws {
        guard let (document, _, viewController) = try await concordance() else { return }
        defer { document.close() }
        let url = temporaryURL("csv")
        defer { try? FileManager.default.removeItem(at: url) }
        let source = [AnalysisSource.Line(label: "Concordance", value: document.displayName ?? "")] + document.sourceLines
        await viewController.export(.init(url: url, format: .csv, includeInlineAttributes: false, includeSource: true, lineLimit: nil),
                                    display: nil, source: source, title: "Concordance").value
        let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\r\n")
        #expect(lines.first?.hasPrefix("Concordance,") == true)
        #expect(lines.contains("Corpus,\(Self.corpus)"))
        let header = try #require(lines.firstIndex(of: "Group,Left,Match,Right"))
        #expect(lines[header - 1].isEmpty, "an empty row between the source and the table")
        #expect(lines.count - header - 1 == 8)
        #expect(ExportMetadata.whereFroms(of: url) == source.map(\.text))
    }

    @Test func aConcordanceAsAWorkbookStopsAtTheLimitAndHasItsSource() async throws {
        guard let (document, _, viewController) = try await concordance() else { return }
        defer { document.close() }
        let url = temporaryURL("xlsx")
        defer { try? FileManager.default.removeItem(at: url) }
        let source = [AnalysisSource.Line(label: "Concordance", value: document.displayName ?? "")] + document.sourceLines
        await viewController.export(.init(url: url, format: .xlsx, includeInlineAttributes: false, includeSource: true, lineLimit: 5),
                                    display: nil, source: source, title: "Concordance \u{2014} test").value
        let files = try AnalysisSourceTests.unzip(Data(contentsOf: url))
        let sheet = try #require(files["xl/worksheets/sheet1.xml"])
        #expect(sheet.components(separatedBy: "<row ").count - 1 == 6, "the header and 5 lines")
        #expect(files["xl/worksheets/sheet2.xml"]?.contains(Self.corpus) == true, "the Source sheet")
        #expect(files["docProps/core.xml"]?.contains("<dc:title>Concordance \u{2014} test</dc:title>") == true)
    }

    @Test func showConcordanceIsOnWhileTheConcordanceIsOpen() async throws {
        guard let (document, _, _) = try await concordance() else { return }
        let source = document.analysisSource()
        #expect(source.concordanceIsOpen)
        let header = AnalysisSourceHeaderView(source: source)
        #expect(header.showButton.isEnabled)
        document.close()
        header.refresh()
        #expect(!source.concordanceIsOpen)
        #expect(!header.showButton.isEnabled)
    }
}
