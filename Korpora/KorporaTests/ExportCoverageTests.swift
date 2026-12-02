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
                                    inlineAttributes: [], source: source, title: "Concordance").value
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
                                    inlineAttributes: [], source: source, title: "Concordance \u{2014} test").value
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
