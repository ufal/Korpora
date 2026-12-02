import Foundation

/// A minimal Excel workbook (.xlsx, Office Open XML) for File > Export…: one sheet per table, the first row bold,
/// numbers as numbers. Excel, Numbers and LibreOffice open it. Text cells are inline (no shared-string table), and
/// the package is a ZIP of stored (uncompressed) entries - both valid, and no library needed.
enum XLSXWriter {
    enum Cell: Equatable {
        case text(String)
        case number(Double)
    }

    struct Sheet {
        var name: String
        var rows: [[Cell]]
    }

    /// Excel's row limit, the header included.
    static let maxRows = 1_048_576

    struct TooManyRows: LocalizedError {
        let rows: Int
        var errorDescription: String? {
            "The table has \(rows.formatted()) rows, more than Excel\u{2019}s \(XLSXWriter.maxRows.formatted()). "
                + "Export it as CSV or tab-separated text instead."
        }
    }

    static func data(_ sheets: [Sheet]) throws -> Data {
        for sheet in sheets where sheet.rows.count > maxRows { throw TooManyRows(rows: sheet.rows.count) }
        var names: [String] = []
        for sheet in sheets {
            var name = sheetName(sheet.name)
            var suffix = 2
            while names.contains(where: { $0.lowercased() == name.lowercased() }) {
                name = String(sheetName(sheet.name).prefix(28)) + " \(suffix)"
                suffix += 1
            }
            names.append(name)
        }
        var files: [(String, Data)] = [
            ("[Content_Types].xml", Data(contentTypes(sheets.count).utf8)),
            ("_rels/.rels", Data(rootRelationships.utf8)),
            ("xl/workbook.xml", Data(workbook(names).utf8)),
            ("xl/_rels/workbook.xml.rels", Data(workbookRelationships(sheets.count).utf8)),
            ("xl/styles.xml", Data(styles.utf8)),
        ]
        for (index, sheet) in sheets.enumerated() {
            files.append(("xl/worksheets/sheet\(index + 1).xml", Data(worksheet(sheet.rows).utf8)))
        }
        return StoredZip.archive(files)
    }

    // MARK: Parts

    private static let header = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n"
    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let relationships = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

    private static func contentTypes(_ count: Int) -> String {
        header + #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">"#
            + #"<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>"#
            + #"<Default Extension="xml" ContentType="application/xml"/>"#
            + #"<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>"#
            + #"<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>"#
            + (1...max(count, 1)).map {
                #"<Override PartName="/xl/worksheets/sheet\#($0).xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>"#
            }.joined()
            + "</Types>"
    }

    private static let rootRelationships = header
        + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#
        + #"<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>"#
        + "</Relationships>"

    private static func workbook(_ names: [String]) -> String {
        header + #"<workbook xmlns="\#(main)" xmlns:r="\#(relationships)"><sheets>"#
            + names.enumerated().map { #"<sheet name="\#(escape($1))" sheetId="\#($0 + 1)" r:id="rId\#($0 + 1)"/>"# }.joined()
            + "</sheets></workbook>"
    }

    private static func workbookRelationships(_ count: Int) -> String {
        header + #"<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">"#
            + (1...max(count, 1)).map {
                #"<Relationship Id="rId\#($0)" Type="\#(relationships)/worksheet" Target="worksheets/sheet\#($0).xml"/>"#
            }.joined()
            + #"<Relationship Id="rId\#(count + 1)" Type="\#(relationships)/styles" Target="styles.xml"/>"#
            + "</Relationships>"
    }

    /// Two cell formats: 0 plain, 1 bold (the first row).
    private static let styles = header + #"<styleSheet xmlns="\#(main)">"#
        + #"<fonts count="2"><font><sz val="12"/><name val="Calibri"/></font><font><b/><sz val="12"/><name val="Calibri"/></font></fonts>"#
        + #"<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>"#
        + #"<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"#
        + #"<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>"#
        + #"<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>"#
        + #"<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>"#
        + "</styleSheet>"

    private static func worksheet(_ rows: [[Cell]]) -> String {
        var xml = header + #"<worksheet xmlns="\#(main)">"# + columns(rows) + "<sheetData>"
        for (rowIndex, row) in rows.enumerated() {
            let r = rowIndex + 1
            xml += #"<row r="\#(r)">"#
            for (columnIndex, cell) in row.enumerated() {
                let reference = column(columnIndex) + String(r)
                let style = rowIndex == 0 ? #" s="1""# : ""
                switch cell {
                case .text(let text):
                    guard !text.isEmpty else { continue }
                    xml += #"<c r="\#(reference)"\#(style) t="inlineStr"><is><t xml:space="preserve">\#(escape(text))</t></is></c>"#
                case .number(let value):
                    guard value.isFinite else { continue }
                    xml += #"<c r="\#(reference)"\#(style)><v>\#(number(value))</v></c>"#
                }
            }
            xml += "</row>"
        }
        return xml + "</sheetData></worksheet>"
    }

    // MARK: Pieces

    /// Each column as wide as its longest value (in characters, as Excel counts width), within reason.
    private static func columns(_ rows: [[Cell]]) -> String {
        let count = rows.map(\.count).max() ?? 0
        guard count > 0 else { return "" }
        var widths = [Int](repeating: 6, count: count)
        for row in rows.prefix(5_000) {
            for (index, cell) in row.enumerated() {
                let length: Int
                switch cell {
                case .text(let text): length = text.count
                case .number(let value): length = number(value).count
                }
                widths[index] = max(widths[index], min(length + 2, 60))
            }
        }
        return "<cols>" + widths.enumerated().map { #"<col min="\#($0 + 1)" max="\#($0 + 1)" width="\#($1)" customWidth="1"/>"# }
            .joined() + "</cols>"
    }

    /// 0 → A, 25 → Z, 26 → AA.
    static func column(_ index: Int) -> String {
        var index = index
        var name = ""
        repeat {
            name = String(UnicodeScalar(UInt8(65 + index % 26))) + name
            index = index / 26 - 1
        } while index >= 0
        return name
    }

    /// At most 31 characters, none of `[]:*?/\`, not empty.
    static func sheetName(_ name: String) -> String {
        let cleaned = String(name.map { "[]:*?/\\".contains($0) ? "-" : $0 }.prefix(31))
            .trimmingCharacters(in: CharacterSet(charactersIn: "'"))
        return cleaned.isEmpty ? "Sheet" : cleaned
    }

    private static func number(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15 ? String(Int64(value)) : String(value)
    }

    /// XML text: the five entities, and without the control characters XML 1.0 doesn't allow.
    static func escape(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\t", "\n", "\r": result.unicodeScalars.append(scalar)
            default:
                if scalar.value < 0x20 || scalar.value == 0xFFFE || scalar.value == 0xFFFF { continue }
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }
}

/// A ZIP archive of stored (uncompressed) entries: what an .xlsx package needs, with nothing to link against.
enum StoredZip {
    static func archive(_ files: [(name: String, data: Data)]) -> Data {
        var archive = Data()
        var central = Data()
        // 1 January 1980, the earliest MS-DOS date.
        let time: UInt16 = 0, date: UInt16 = (1 << 5) | 1
        for (name, data) in files {
            let nameBytes = Data(name.utf8)
            let crc = crc32(data)
            let offset = UInt32(archive.count)
            archive.append(le32(0x0403_4B50))
            archive.append(le16(20)); archive.append(le16(0x0800)); archive.append(le16(0))
            archive.append(le16(time)); archive.append(le16(date))
            archive.append(le32(crc)); archive.append(le32(UInt32(data.count))); archive.append(le32(UInt32(data.count)))
            archive.append(le16(UInt16(nameBytes.count))); archive.append(le16(0))
            archive.append(nameBytes)
            archive.append(data)

            central.append(le32(0x0201_4B50))
            central.append(le16(20)); central.append(le16(20)); central.append(le16(0x0800)); central.append(le16(0))
            central.append(le16(time)); central.append(le16(date))
            central.append(le32(crc)); central.append(le32(UInt32(data.count))); central.append(le32(UInt32(data.count)))
            central.append(le16(UInt16(nameBytes.count))); central.append(le16(0)); central.append(le16(0))
            central.append(le16(0)); central.append(le16(0)); central.append(le32(0))
            central.append(le32(offset))
            central.append(nameBytes)
        }
        let centralOffset = UInt32(archive.count)
        archive.append(central)
        archive.append(le32(0x0605_4B50))
        archive.append(le16(0)); archive.append(le16(0))
        archive.append(le16(UInt16(files.count))); archive.append(le16(UInt16(files.count)))
        archive.append(le32(UInt32(central.count))); archive.append(le32(centralOffset))
        archive.append(le16(0))
        return archive
    }

    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        return crc ^ 0xFFFF_FFFF
    }

    private static func le16(_ value: UInt16) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    private static func le32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
}
