import Foundation
import KorporaEngine

enum ConcordanceExportFormat {
    case commaSeparated
    case tabSeparated
}

/// Turns concordance rows into exportable text - pure, AppKit-free logic
/// (mirrors `KWICFormatter`'s own precedent for keeping formatting
/// separate from file/panel plumbing), so it's unit-testable without a
/// live corpus or a window. Exports exactly the four columns visible in
/// the table (Group, Left, Match, Right) - whatever sort/filter/sample/
/// line-groups are currently applied, since it reads `rows` as given
/// rather than re-querying anything.
enum ConcordanceExporter {
    /// The colours of a workbook's styled cells (`RRGGBB`, as they look in light mode): the match, inline attributes,
    /// and each query token's when the match is drawn in node colours (nil: it isn't).
    struct Colours: Equatable {
        var match: String
        var attribute: String
        var nodes: [String]?
    }

    /// `inlineAttributes`, when non-empty, appends each listed attribute's
    /// value in brackets after its token (e.g. "fox[NN]") - unlike the
    /// on-screen KWIC display (`KWICFormatter`), a plain-text cell has no
    /// separate column/color to hang a secondary attribute off of, and Left/
    /// Match/Right can each hold many words, so "in brackets after each
    /// word" (rather than, say, one combined suffix per cell) is what keeps
    /// each value attached to the word it actually describes.
    static func export(rows: [ConcordanceRow], format: ConcordanceExportFormat, inlineAttributes: [String] = []) -> String {
        export(rows: rows, format: format, display: display(inlineAttributes))
    }

    /// The same with the attributes of each part as the table shows them (`AttributeDisplay`: the match's, the
    /// context's, each query token's own); nil shows none.
    static func export(rows: [ConcordanceRow], format: ConcordanceExportFormat, display: AttributeDisplay?) -> String {
        var lines = [header(format: format)]
        lines.append(contentsOf: rows.map { line(for: $0, format: format, display: display) })
        // CRLF, not LF - the conventional CSV/TSV line ending (RFC 4180),
        // and harmless either way for a plain-text viewer.
        return lines.joined(separator: "\r\n")
    }

    /// The heading line (no line ending), for an export written a chunk at a time with `lines(for:)`.
    static func header(format: ConcordanceExportFormat) -> String {
        TableExporter.join(["Group", "Left", "Match", "Right"], format: format)
    }

    /// Each row as a line preceded by a CRLF, so chunks follow the header (or one another) directly.
    static func lines(for rows: [ConcordanceRow], format: ConcordanceExportFormat, inlineAttributes: [String] = []) -> String {
        lines(for: rows, format: format, display: display(inlineAttributes))
    }

    static func lines(for rows: [ConcordanceRow], format: ConcordanceExportFormat, display: AttributeDisplay?) -> String {
        rows.map { "\r\n" + line(for: $0, format: format, display: display) }.joined()
    }

    /// One list for every part, as before the parts had their own.
    private static func display(_ inlineAttributes: [String]) -> AttributeDisplay? {
        inlineAttributes.isEmpty ? nil : AttributeDisplay(match: AttributePlacement(inline: inlineAttributes))
    }

    private static func line(for row: ConcordanceRow, format: ConcordanceExportFormat, display: AttributeDisplay?) -> String {
        let context = display?.effectiveContext.inline ?? []
        return TableExporter.join([String(row.group),
                                   text(for: row.line.leftTokens, inline: context, nodes: [:]),
                                   text(for: row.line.kwicTokens, inline: display?.match.inline ?? [], nodes: display?.nodes ?? [:]),
                                   text(for: row.line.rightTokens, inline: context, nodes: [:])],
                                  format: format)
    }

    // MARK: Workbook

    /// The heading row of a workbook (`header` as cells).
    static let headerCells: [XLSXWriter.Cell] = ["Group", "Left", "Match", "Right"].map { .text($0) }

    /// Column widths for a workbook: the context columns wide, the match narrower.
    static let workbookWidths = [8, 50, 24, 50]

    /// The columns aligned as in the table: the left context to the right, the match centred.
    static let workbookAlignments: [XLSXWriter.Alignment?] = [.center, .right, .center, .left]

    /// Rows as plain workbook cells (the group a number), the attributes as in `export(rows:format:inlineAttributes:)`.
    static func cells(for rows: [ConcordanceRow], inlineAttributes: [String] = []) -> [[XLSXWriter.Cell]] {
        let display = display(inlineAttributes)
        let context = display?.effectiveContext.inline ?? []
        return rows.map { row in
            [.number(Double(row.group)),
             .text(text(for: row.line.leftTokens, inline: context, nodes: [:])),
             .text(text(for: row.line.kwicTokens, inline: display?.match.inline ?? [], nodes: [:])),
             .text(text(for: row.line.rightTokens, inline: context, nodes: [:]))]
        }
    }

    /// Rows as styled workbook cells that read like the table: the words of the match bold in the match colour (or
    /// each in its query token's colour), a word between them plain, inline attributes after their word as "/value"
    /// in the attribute colour - each part with its own attributes (`display`; nil: none).
    static func styledCells(for rows: [ConcordanceRow], display: AttributeDisplay?, colours: Colours) -> [[XLSXWriter.Cell]] {
        let context = display?.effectiveContext.inline ?? []
        return rows.map { row in
            [.number(Double(row.group)),
             styled(row.line.leftTokens, inline: context, nodes: [:], highlighted: false, colours: colours),
             styled(row.line.kwicTokens, inline: display?.match.inline ?? [], nodes: display?.nodes ?? [:],
                    highlighted: true, colours: colours),
             styled(row.line.rightTokens, inline: context, nodes: [:], highlighted: false, colours: colours)]
        }
    }

    private static func styled(_ tokens: [KWICToken], inline: [String], nodes: [Int: AttributePlacement], highlighted: Bool,
                               colours: Colours) -> XLSXWriter.Cell {
        let line = KWICFormatter.displayLine(for: tokens, inlineAttributes: inline, tooltipAttributes: [], nodePlacements: nodes)
        var runs: [XLSXWriter.Run] = []
        for segment in line.segments {
            let run: XLSXWriter.Run
            switch segment.kind {
            case .secondaryAttribute:
                run = XLSXWriter.Run(segment.text, color: colours.attribute)
            case .word where highlighted && segment.isMatch && !segment.text.allSatisfy(\.isWhitespace):
                let nodeColour = segment.node.flatMap { node in colours.nodes.map { $0[node % max($0.count, 1)] } }
                run = XLSXWriter.Run(segment.text, bold: true, color: nodeColour ?? colours.match)
            case .word:
                run = XLSXWriter.Run(segment.text)
            }
            // Neighbours that look the same are one run.
            if let last = runs.last, last.bold == run.bold, last.color == run.color {
                runs[runs.count - 1] = XLSXWriter.Run(last.text + run.text, bold: run.bold, color: run.color)
            } else {
                runs.append(run)
            }
        }
        return runs.contains { $0.bold || $0.color != nil } ? .rich(runs) : .text(runs.map(\.text).joined())
    }

    /// The words, each with its attributes in brackets: a query token's own list where it has one, else `inline`.
    private static func text(for tokens: [KWICToken], inline: [String], nodes: [Int: AttributePlacement]) -> String {
        tokens.map { token in
            let attributes = token.node.flatMap { nodes[$0]?.inline } ?? inline
            let extras = attributes.compactMap { token.secondaryAttributes[$0] }
            guard !extras.isEmpty else { return token.word }
            return "\(token.word)[\(extras.joined(separator: "/"))]"
        }.joined(separator: " ")
    }
}
