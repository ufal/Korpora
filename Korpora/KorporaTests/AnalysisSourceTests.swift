import Cocoa
import Testing
import KorporaEngine
@testable import Korpora

/// Which concordance an analysis window's results come from, and that exports keep it
/// (docs/project-plan.md, "Where results come from").
@MainActor @Suite(.serialized) struct AnalysisSourceTests {
    private let lines = [AnalysisSource.Line(label: "Corpus", value: "cats"),
                         AnalysisSource.Line(label: "Query", value: #"[lemma="cat"]"#),
                         AnalysisSource.Line(label: "Hits", value: "5 hits")]

    private func document() -> ConcordanceDocument {
        let document = ConcordanceDocument()
        document.corpusName = "cats"
        document.initialQuery = #"[lemma="cat"]"#
        return document
    }

    private var table: FrequencyTable {
        FrequencyTable(fields: [FrequencyField(attribute: "lemma")],
                       rows: [FrequencyRow(values: ["cat"], count: 5, percent: 100, perMillion: 12.5),
                              FrequencyRow(values: ["007"], count: 1, percent: 20)],
                       totalMatches: 5)
    }

    @Test func theConcordanceDocumentSaysWhereItsResultsComeFrom() {
        let document = document()
        let source = document.analysisSource()
        #expect(source.concordanceName == document.displayName)
        #expect(source.lines.map(\.label) == ["Corpus", "Query"])
        #expect(source.lines[1].value == #"[lemma="cat"]"#)
        #expect(source.title("Frequencies: lemma") == "Frequencies: lemma \u{2014} \(document.displayName ?? "")")
        #expect(source.allLines([.init(label: "Frequencies of", value: "lemma")]).map(\.label)
                == ["Concordance", "Corpus", "Query", "Frequencies of"])
        #expect(!source.concordanceIsOpen, "no window yet")
    }

    @Test func theTitleFollowsTheConcordancesName() throws {
        let document = document()
        let controller = FrequencyWindowController(table: table, sortKeys: [], source: document.analysisSource())
        let window = try #require(controller.window)
        #expect(window.title == "Frequencies: lemma \u{2014} \(document.displayName ?? "")")
        // Saved or renamed: the title says the concordance's new name, as its own window does.
        document.fileURL = URL(fileURLWithPath: "/tmp/Cats of Prague.corpconc")
        #expect(window.title.hasPrefix("Frequencies: lemma \u{2014} Cats of Prague"))
        #expect(window.title == "Frequencies: lemma \u{2014} \(document.displayName ?? "")")
    }

    @Test func theTableWindowsShowTheSourceAboveTheResults() throws {
        let source = AnalysisSource(document: nil, name: "Untitled 3", lines: lines)
        let frequencies = FrequencyWindowController(table: table, sortKeys: [], minFrequency: 2, source: source)
        let viewController = try #require(frequencies.window?.contentViewController as? FrequencyViewController)
        _ = viewController.view
        let header = try #require(viewController.sourceHeader)
        #expect(header.shownLines == ["Concordance: Untitled 3", "Corpus: cats", #"Query: [lemma="cat"]"#, "Hits: 5 hits",
                                      "Frequencies of: lemma, frequency at least 2"])
        #expect(!header.showButton.isEnabled, "the concordance is closed")
        let collocations = CollocationWindowController(spec: CollocationSpec(attribute: "lemma"), items: [], source: source)
        #expect(collocations.window?.title == "Collocations: lemma \u{2014} Untitled 3")
        let dispersion = DispersionWindowController(query: "x", distribution: HitDistribution(counts: [1], corpusSize: 10),
                                                    source: source)
        #expect(dispersion.window?.title == "Dispersion: x \u{2014} Untitled 3")
        let info = ConcordanceDocument.ExtendedContextInfo(corpusName: "cats", documentLabel: "id: d1", sentenceLabel: nil)
        let context = ExtendedContextWindowController(info: info, before: "a", match: "b", after: "c", source: source)
        #expect(context.window?.title == "Extended Context \u{2014} Untitled 3")
        let passage = try #require(context.window?.contentViewController as? ExtendedContextDetailViewController)
        #expect(passage.sourceLines.map(\.text).last == "Document: id: d1")
    }

    // MARK: Exports

    @Test func aTextTableHasTheSourceRowsAboveItWhenChosen() throws {
        let data = try ExportPanel.data(TableExporter.table(table), name: "Frequencies", format: .csv, source: lines)
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.hasPrefix("Corpus,cats\r\nQuery,\"[lemma=\"\"cat\"\"]\"\r\nHits,5 hits\r\n\r\nlemma,Freq,%,Per million\r\n"))
        let bare = try ExportPanel.data(TableExporter.table(table), name: "Frequencies", format: .tsv, source: [])
        #expect(String(data: bare, encoding: .utf8)?.hasPrefix("lemma\tFreq") == true)
    }

    @Test func aWorkbookHasTheTableAndASourceSheet() throws {
        let data = try ExportPanel.data(TableExporter.table(table), name: "Frequencies", format: .xlsx, source: lines)
        let files = try Self.unzip(data)
        #expect(files.keys.contains("xl/worksheets/sheet1.xml"))
        let workbook = try #require(files["xl/workbook.xml"])
        #expect(workbook.contains(#"name="Frequencies""#) && workbook.contains(#"name="Source""#))
        let sheet = try #require(files["xl/worksheets/sheet1.xml"])
        #expect(sheet.contains(#"<c r="B2"><v>5</v></c>"#), "a count is a number")
        #expect(sheet.contains(#"<c r="D2"><v>12.5</v></c>"#))
        #expect(sheet.contains(#"<t xml:space="preserve">007</t>"#), "a word stays text")
        let source = try #require(files["xl/worksheets/sheet2.xml"])
        #expect(source.contains("[lemma=&quot;cat&quot;]"))
        let noSource = try Self.unzip(ExportPanel.data(TableExporter.table(table), name: "F", format: .xlsx, source: []))
        #expect(noSource["xl/worksheets/sheet2.xml"] == nil)
    }

    @Test func aWorkbookHasTitleAndCommentsInItsProperties() throws {
        let data = try ExportPanel.data(TableExporter.table(table), name: "Frequencies", format: .xlsx, source: [],
                                        properties: .init(title: "Frequencies: lemma \u{2014} Untitled 3",
                                                          description: lines.map(\.text).joined(separator: "\n")))
        let files = try Self.unzip(data)
        let core = try #require(files["docProps/core.xml"])
        #expect(core.contains("<dc:title>Frequencies: lemma \u{2014} Untitled 3</dc:title>"))
        #expect(core.contains("<dc:description>Corpus: cats\nQuery: [lemma=&quot;cat&quot;]\nHits: 5 hits</dc:description>"))
        #expect(core.contains("<dc:creator>Korpora</dc:creator>"))
        #expect(files["[Content_Types].xml"]?.contains("/docProps/core.xml") == true)
        #expect(files["_rels/.rels"]?.contains("docProps/core.xml") == true)
        #expect(files["xl/worksheets/sheet2.xml"] == nil, "no Source sheet when it was left out")
    }

    @Test func aStreamedSheetStopsAtItsLimitAndPacksIntoAWorkbook() throws {
        let sheet = try XLSXWriter.SheetStream(name: "Concordance", widths: ConcordanceExporter.workbookWidths, maxRows: 4)
        try sheet.append([ConcordanceExporter.headerCells])
        for chunk in 0..<3 {
            try sheet.append([[.number(0), .text("left \(chunk)"), .text("cat"), .text("right")],
                              [.number(1), .text("a<b"), .rich([.init("cat \(chunk)", bold: true)]), .text("")]])
        }
        #expect(sheet.rowCount == 4)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("korpora-\(UUID().uuidString).xlsx")
        defer { try? FileManager.default.removeItem(at: url) }
        try XLSXWriter.write(sheet, then: [TableExporter.sourceSheet(lines)],
                             properties: .init(title: "Concordance", description: "x"), to: url)
        let files = try Self.unzip(Data(contentsOf: url))
        let xml = try #require(files["xl/worksheets/sheet1.xml"])
        #expect(xml.components(separatedBy: "<row ").count - 1 == 4)
        #expect(xml.contains("<cols>") && xml.contains("a&lt;b") && xml.hasSuffix("</sheetData></worksheet>"))
        #expect(files["xl/worksheets/sheet2.xml"]?.contains("Corpus") == true)
        // The rich cells that fit, in the streamed sheet's shared strings, in order.
        #expect(xml.contains(#"<c r="C3" s="3" t="s"><v>0</v></c>"#) || xml.contains(#"<c r="C3" t="s"><v>0</v></c>"#))
        let strings = try #require(files["xl/sharedStrings.xml"])
        #expect(strings.components(separatedBy: "<si>").count - 1 == 1, "the row cut off adds none")
        #expect(strings.contains(">cat 0</t>") && !strings.contains(">cat 1</t>") && strings.hasSuffix("</sst>"))
    }

    @Test func zipChecksumsAndColumnNames() {
        #expect(StoredZip.crc32(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect([0, 25, 26, 51, 52, 701, 702].map(XLSXWriter.column) == ["A", "Z", "AA", "AZ", "BA", "ZZ", "AAA"])
        #expect(XLSXWriter.sheetName("a/b: [c]") == "a-b- -c-")
        #expect(XLSXWriter.escape("a\u{1}<b>&") == "a&lt;b&gt;&amp;")
    }

    @Test func thePassageInRichTextAndWordKeepsItsSourceAndColours() throws {
        let passage = NSMutableAttributedString(string: "before ", attributes: [.foregroundColor: NSColor.labelColor])
        passage.append(NSAttributedString(string: "match", attributes: [.foregroundColor: NSColor.systemRed]))
        for format in [ExportFormatOption.rtf, .docx] {
            let data = try PassageExporter.data(passage, format: format, title: "Extended Context \u{2014} Untitled 3",
                                                source: lines, metadata: lines)
            var properties: NSDictionary?
            let back = try NSAttributedString(data: data, options: [:], documentAttributes: &properties)
            #expect(back.string.hasPrefix("Corpus: cats\nQuery: [lemma=\"cat\"]\nHits: 5 hits\n\nbefore match"), "\(format.key)")
            #expect((properties?[NSAttributedString.DocumentAttributeKey.comment.rawValue] as? String)?.contains("Corpus: cats") == true,
                    "\(format.key)")
            let colour = back.attribute(.foregroundColor, at: (back.string as NSString).range(of: "before").location,
                                        effectiveRange: nil) as? NSColor
            #expect(colour?.usingColorSpace(.sRGB).map { $0.brightnessComponent < 0.5 } == true, "dark text on a white page")
        }
        let plain = try PassageExporter.data(passage, format: .plainText, title: "", source: [], metadata: lines)
        #expect(String(data: plain, encoding: .utf8) == "before match\n")
    }

    @Test func theSourceIsInTheFilesMetadata() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("korpora-\(UUID().uuidString).csv")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("x".utf8).write(to: url)
        ExportMetadata.write(lines, to: url)
        #expect(ExportMetadata.whereFroms(of: url) == lines.map(\.text))
    }

    /// The entries of the ZIP `StoredZip` writes (deflated), as text, each checked against its checksum.
    static func unzip(_ data: Data) throws -> [String: String] {
        var files: [String: String] = [:]
        var offset = 0
        let bytes = [UInt8](data)
        func u16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
        func u32(_ at: Int) -> Int { u16(at) | u16(at + 2) << 16 }
        while offset + 30 <= bytes.count, u32(offset) == 0x0403_4B50 {
            #expect(u16(offset + 8) == 8, "deflated")
            let compressed = u32(offset + 18), size = u32(offset + 22)
            let nameLength = u16(offset + 26), extra = u16(offset + 28)
            let name = String(decoding: bytes[(offset + 30)..<(offset + 30 + nameLength)], as: UTF8.self)
            let start = offset + 30 + nameLength + extra
            let content = try (Data(bytes[start..<(start + compressed)]) as NSData).decompressed(using: .zlib) as Data
            #expect(content.count == size, "\(name)")
            #expect(StoredZip.crc32(content) == UInt32(u32(offset + 14)), "\(name)")
            files[name] = String(decoding: content, as: UTF8.self)
            offset = start + compressed
        }
        return files
    }
}
