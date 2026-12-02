import Foundation
import Testing
import KorporaEngine
@testable import Korpora

@Suite struct TableExporterTests {
    @Test func rowsAreJoinedWithCRLFAndQuotedForCSV() {
        let text = TableExporter.export(
            header: ["Word", "Note"], rows: [["a,b", "say \"hi\""], ["plain", ""]], format: .commaSeparated)
        #expect(text == "Word,Note\r\n\"a,b\",\"say \"\"hi\"\"\"\r\nplain,")
    }

    @Test func tabSeparatedReplacesTabsAndNewlines() {
        let text = TableExporter.export(header: ["A", "B"], rows: [["x\ty", "line\nbreak"]], format: .tabSeparated)
        #expect(text == "A\tB\r\nx y\tline break")
    }

    @Test func theFormatFollowsTheFileExtension() {
        #expect(TableExporter.format(forPathExtension: "csv") == .commaSeparated)
        #expect(TableExporter.format(forPathExtension: "CSV") == .commaSeparated)
        #expect(TableExporter.format(forPathExtension: "tsv") == .tabSeparated)
        #expect(TableExporter.format(forPathExtension: "txt") == .tabSeparated)
    }

    @Test func aFrequencyTableKeepsItsRowOrderAndNamesNodeFields() {
        let table = FrequencyTable(
            fields: [FrequencyField(node: "a", attribute: "lemma"), FrequencyField(attribute: "upos")],
            rows: [FrequencyRow(values: ["give", "VERB"], count: 12_345, percent: 61.7),
                   FrequencyRow(values: ["take", "NOUN"], count: 3, percent: 0.014)],
            totalMatches: 20_000)
        let lines = TableExporter.export(table, format: .commaSeparated).components(separatedBy: "\r\n")
        #expect(lines[0] == "a.lemma,upos,Freq,%")
        #expect(lines[1] == "give,VERB,12345,61.70")
        #expect(lines[2] == "take,NOUN,3,0.01")
    }

    @Test func perMillionIsAColumnOnlyWhenSomeRowHasIt() {
        let table = FrequencyTable(
            fields: [FrequencyField(attribute: "form")],
            rows: [FrequencyRow(values: ["x"], count: 1, percent: 50, perMillion: 1234.5),
                   FrequencyRow(values: ["y"], count: 1, percent: 50)],
            totalMatches: 2)
        let lines = TableExporter.export(table, format: .tabSeparated).components(separatedBy: "\r\n")
        #expect(lines == ["form\tFreq\t%\tPer million", "x\t1\t50.00\t1234.50", "y\t1\t50.00\t"])
    }

    @Test func collocationsHaveTheirFourColumns() {
        let items = [CollocationItem(word: "big", freq: 1200, cnt: 30, score: 9.87654)]
        let lines = TableExporter.export(items, format: .tabSeparated).components(separatedBy: "\r\n")
        #expect(lines == ["Word\tFreq\tCo-occurrences\tScore", "big\t1200\t30\t9.877"])
    }
}
