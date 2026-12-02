import Foundation
import KorporaEngine

/// Delimited text (CSV or tab-separated) for any table of results - pure, AppKit-free, like
/// `ConcordanceExporter`, which shares its escaping. A spreadsheet opens either file.
enum TableExporter {
    /// A header and rows as one text, lines ended CRLF (RFC 4180) with none after the last.
    static func export(header: [String], rows: [[String]], format: ConcordanceExportFormat) -> String {
        ([header] + rows).map { join($0, format: format) }.joined(separator: "\r\n")
    }

    /// CSV for a `.csv` name, tab-separated for anything else (the save panel offers both).
    static func format(forPathExtension pathExtension: String) -> ConcordanceExportFormat {
        pathExtension.lowercased() == "csv" ? .commaSeparated : .tabSeparated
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

    /// A frequency table as shown (its rows in the order on screen). Numbers are plain, not grouped, for a spreadsheet.
    static func export(_ table: FrequencyTable, format: ConcordanceExportFormat) -> String {
        let withPerMillion = table.rows.contains { $0.perMillion != nil }
        let names = table.fields.map { field in field.node.map { "\($0).\(field.attribute)" } ?? field.attribute }
        let header = names + ["Freq", "%"] + (withPerMillion ? ["Per million"] : [])
        let rows = table.rows.map { row -> [String] in
            let values = table.fields.indices.map { row.values.indices.contains($0) ? row.values[$0] : "" }
            return values + [String(row.count), number(row.percent, digits: 2)]
                + (withPerMillion ? [row.perMillion.map { number($0, digits: 2) } ?? ""] : [])
        }
        return export(header: header, rows: rows, format: format)
    }

    static func export(_ items: [CollocationItem], format: ConcordanceExportFormat) -> String {
        export(header: ["Word", "Freq", "Co-occurrences", "Score"],
               rows: items.map { [$0.word, String($0.freq), String($0.cnt), number($0.score, digits: 3)] },
               format: format)
    }

    /// Always a decimal point, whatever the locale: the file is for other programs.
    private static func number(_ value: Double, digits: Int) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }
}
