import Foundation
import KorporaEngine

/// Delimited text (CSV or tab-separated) for any table of results - pure, AppKit-free, like
/// `ConcordanceExporter`, which shares its escaping. A spreadsheet opens either file.
enum TableExporter {
    /// A header and rows as one text, lines ended CRLF (RFC 4180) with none after the last.
    static func export(header: [String], rows: [[String]], format: ConcordanceExportFormat) -> String {
        ([header] + rows).map { join($0, format: format) }.joined(separator: "\r\n")
    }

    /// Where the results came from, as label-value rows above the table and an empty row after them, so the
    /// table's own header follows (KonText's exports do the same). The user can leave them out in the Export panel.
    static func sourceRows(_ lines: [AnalysisSource.Line], format: ConcordanceExportFormat) -> String {
        guard !lines.isEmpty else { return "" }
        return lines.map { join([$0.label, $0.value], format: format) + "\r\n" }.joined() + "\r\n"
    }

    static func join(_ fields: [String], format: ConcordanceExportFormat) -> String {
        fields.map { field($0, format: format) }.joined(separator: format == .commaSeparated ? "," : "\t")
    }

    static func field(_ value: String, format: ConcordanceExportFormat) -> String {
        switch format {
        case .tabSeparated:
            // TSV has no standard escaping convention the way CSV's
            // quoting does - a literal tab/newline in real corpus text
            // would silently break column alignment, so replace rather
            // than try to escape it.
            return value.replacingOccurrences(of: "\t", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .replacingOccurrences(of: "\r", with: " ")
        case .commaSeparated:
            guard value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") else {
                return value
            }
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
    }

    // MARK: Tables

    /// A table to export: as text for CSV and tab-separated files (numbers rounded as shown), and as cells for a
    /// workbook (numbers whole).
    struct ExportTable {
        var header: [String]
        var rows: [[String]]
        var cells: [[XLSXWriter.Cell]]

        func text(_ format: ConcordanceExportFormat) -> String {
            TableExporter.export(header: header, rows: rows, format: format)
        }

        /// The table as a workbook sheet, its header the first row.
        func sheet(named name: String) -> XLSXWriter.Sheet {
            XLSXWriter.Sheet(name: name, rows: [header.map { .text($0) }] + cells)
        }
    }

    /// The source lines as a two-column sheet ("Source"), for a workbook.
    static func sourceSheet(_ lines: [AnalysisSource.Line]) -> XLSXWriter.Sheet {
        XLSXWriter.Sheet(name: "Source", rows: lines.map { [.text($0.label), .text($0.value)] }, hasHeader: false)
    }

    /// A frequency table as shown (its rows in the order on screen). Numbers are plain, not grouped, for a spreadsheet.
    static func table(_ table: FrequencyTable) -> ExportTable {
        let withPerMillion = table.rows.contains { $0.perMillion != nil }
        let names = table.fields.map { field in field.node.map { "\($0).\(field.attribute)" } ?? field.attribute }
        let header = names + ["Freq", "%"] + (withPerMillion ? ["Per million"] : [])
        var rows: [[String]] = [], cells: [[XLSXWriter.Cell]] = []
        for row in table.rows {
            let values = table.fields.indices.map { row.values.indices.contains($0) ? row.values[$0] : "" }
            rows.append(values + [String(row.count), number(row.percent, digits: 2)]
                + (withPerMillion ? [row.perMillion.map { number($0, digits: 2) } ?? ""] : []))
            cells.append(values.map { .text($0) } + [.number(Double(row.count)), .number(row.percent)]
                + (withPerMillion ? [row.perMillion.map { .number($0) } ?? .text("")] : []))
        }
        return ExportTable(header: header, rows: rows, cells: cells)
    }

    static func table(_ items: [CollocationItem]) -> ExportTable {
        ExportTable(header: ["Word", "Freq", "Co-occurrences", "Score"],
                    rows: items.map { [$0.word, String($0.freq), String($0.cnt), number($0.score, digits: 3)] },
                    cells: items.map { [.text($0.word), .number(Double($0.freq)), .number(Double($0.cnt)), .number($0.score)] })
    }

    static func export(_ table: FrequencyTable, format: ConcordanceExportFormat) -> String {
        self.table(table).text(format)
    }

    static func export(_ items: [CollocationItem], format: ConcordanceExportFormat) -> String {
        table(items).text(format)
    }

    /// Always a decimal point, whatever the locale: the file is for other programs.
    private static func number(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }
}
