import Compression
import Foundation

/// A minimal Excel workbook (.xlsx, Office Open XML) for File > Export…: one sheet per table, the first row bold,
/// numbers as numbers, columns as wide as their contents, and the document properties Excel shows in File > Properties
/// (title, and the source as Comments). Excel, Numbers and LibreOffice open it. Plain text cells are inline; rich text
/// (bold, colour) goes in the shared-string table, one entry per cell, because Numbers shows the runs of an inline
/// string as plain text. The package is a ZIP of deflated entries (Apple's Compression framework) - no library needed.
///
/// A sheet is either built whole (`Sheet`, for a table of results) or written a chunk of rows at a time to a
/// temporary file (`SheetStream`, for a concordance of up to a million lines), and the workbook is then written
/// straight to its file.
enum XLSXWriter {
    enum Cell: Equatable {
        case text(String)
        case number(Double)
        /// Text in pieces that look different (rich text).
        case rich([Run])
    }

    /// A piece of rich text: bold or not, in a colour (`RRGGBB`) or the default.
    struct Run: Equatable {
        var text: String
        var bold = false
        var color: String?

        init(_ text: String, bold: Bool = false, color: String? = nil) {
            self.text = text
            self.bold = bold
            self.color = color
        }
    }

    /// How a column's cells (not its header) are aligned.
    enum Alignment: Equatable {
        case left, center, right

        /// The cell format (`styles`) with this alignment.
        var style: Int {
            switch self {
            case .left: 2
            case .center: 3
            case .right: 4
            }
        }
    }

    struct Sheet {
        var name: String
        var rows: [[Cell]]
        var alignments: [Alignment?] = []
        /// Whether the first row holds the column headings (bold, centred); not for a list of labels and values.
        var hasHeader = true
    }

    /// What Excel shows in a workbook's properties.
    struct Properties {
        var title: String
        /// Shown as Comments (Excel) or Description: the source lines.
        var description: String
        var created = Date()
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

    /// A workbook of `sheets`, in memory.
    static func data(_ sheets: [Sheet], properties: Properties? = nil) throws -> Data {
        for sheet in sheets where sheet.rows.count > maxRows { throw TooManyRows(rows: sheet.rows.count) }
        var data = Data()
        try write(sheets.map { .whole($0) }, strings: SharedStrings(), properties: properties) { data.append($0) }
        return data
    }

    /// A workbook whose first sheet was written as `stream` (finished here), then `sheets`, written to `url`.
    static func write(_ stream: SheetStream, then sheets: [Sheet], properties: Properties?, to url: URL) throws {
        try stream.finish()
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try write([.streamed(stream)] + sheets.map { .whole($0) }, strings: stream.strings, properties: properties) {
            try handle.write(contentsOf: $0)
        }
        try handle.close()
    }

    private enum SheetSource {
        case whole(Sheet)
        case streamed(SheetStream)

        var name: String {
            switch self {
            case .whole(let sheet): sheet.name
            case .streamed(let stream): stream.name
            }
        }
    }

    private static func write(_ sheets: [SheetSource], strings: SharedStrings, properties: Properties?,
                              to sink: (Data) throws -> Void) throws {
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
        // The whole sheets' rich text joins the shared strings before they are closed.
        var sheetEntries: [StoredZip.Entry] = []
        for (index, sheet) in sheets.enumerated() {
            let name = "xl/worksheets/sheet\(index + 1).xml"
            switch sheet {
            case .whole(let whole):
                sheetEntries.append(.data(name, Data(try worksheet(whole, strings: strings).utf8)))
            case .streamed(let stream):
                sheetEntries.append(stream.part.entry(name))
            }
        }
        let stringsEntry = try strings.finish()
        var entries: [StoredZip.Entry] = [
            .data("[Content_Types].xml", Data(contentTypes(sheets.count, properties: properties != nil,
                                                           sharedStrings: stringsEntry != nil).utf8)),
            .data("_rels/.rels", Data(rootRelationships(properties: properties != nil).utf8)),
        ]
        if let properties {
            entries.append(.data("docProps/core.xml", Data(coreProperties(properties).utf8)))
            entries.append(.data("docProps/app.xml", Data(appProperties.utf8)))
        }
        entries += [
            .data("xl/workbook.xml", Data(workbook(names).utf8)),
            .data("xl/_rels/workbook.xml.rels", Data(workbookRelationships(sheets.count, sharedStrings: stringsEntry != nil).utf8)),
            .data("xl/styles.xml", Data(styles.utf8)),
        ]
        entries += sheetEntries
        if let stringsEntry { entries.append(stringsEntry) }
        try StoredZip.write(entries, to: sink)
    }

    // MARK: A sheet written a chunk at a time

    /// A worksheet written to a temporary file as rows arrive, deflated as it goes, its column widths given up front
    /// (they come before the rows in the file); its rich text goes to shared strings of its own, written the same way.
    /// The first row is the header (bold). `finish` closes the sheet; the files are removed when this goes.
    final class SheetStream {
        let name: String
        let part: DeflatedPart
        let strings: SharedStrings
        private(set) var rowCount = 0
        /// The most rows it takes, the header included.
        let maxRows: Int
        private let alignments: [Alignment?]

        init(name: String, widths: [Int], alignments: [Alignment?] = [], maxRows: Int = XLSXWriter.maxRows) throws {
            self.name = name
            self.maxRows = maxRows
            self.alignments = alignments
            part = try DeflatedPart()
            strings = try SharedStrings(part: DeflatedPart())
            try part.write(XLSXWriter.header + #"<worksheet xmlns="\#(XLSXWriter.main)">"# + XLSXWriter.columns(widths) + "<sheetData>")
        }

        var url: URL { part.url }
        var size: Int { part.size }

        /// Rows that fit: at most `maxRows` in all; the rest are left out (the caller asked first).
        func append(_ rows: [[Cell]]) throws {
            let room = maxRows - rowCount
            guard room > 0 else { return }
            var xml = ""
            for row in rows.prefix(room) {
                xml += try XLSXWriter.row(row, index: rowCount, alignments: alignments, strings: strings)
                rowCount += 1
            }
            try part.write(xml)
        }

        func finish() throws {
            guard !part.isFinished else { return }
            try part.write("</sheetData></worksheet>")
            try part.finish()
        }
    }

    /// The shared-string table: each rich cell's runs, one entry per cell (no sharing; it is there for the runs). In
    /// memory, or deflated into a temporary file for a streamed sheet. Absent from the workbook when nothing uses it.
    final class SharedStrings {
        private(set) var count = 0
        private var memory = ""
        private let part: DeflatedPart?
        private static let start = XLSXWriter.header + #"<sst xmlns="\#(XLSXWriter.main)">"#

        init(part: DeflatedPart? = nil) throws {
            self.part = part
            try part?.write(Self.start)
        }

        /// Adds an entry (`<r>` runs) and gives its index.
        func add(_ runs: String) throws -> Int {
            let xml = "<si>" + runs + "</si>"
            if let part { try part.write(xml) } else { memory += xml }
            count += 1
            return count - 1
        }

        /// `xl/sharedStrings.xml`, or nil when no cell uses it.
        func finish() throws -> StoredZip.Entry? {
            guard count > 0 else { return nil }
            let name = "xl/sharedStrings.xml"
            guard let part else { return .data(name, Data((Self.start + memory + "</sst>").utf8)) }
            if !part.isFinished {
                try part.write("</sst>")
                try part.finish()
            }
            return part.entry(name)
        }
    }

    /// A part of the package written to a temporary file a piece at a time, deflated as it goes, with its checksum
    /// and sizes kept for the ZIP. The file is removed when this goes.
    final class DeflatedPart {
        let url: URL
        private let handle: FileHandle
        private let deflater = Deflater()
        private var crcState = StoredZip.crcStart
        /// Bytes of XML, and of the deflated file.
        private(set) var size = 0
        private(set) var compressedSize = 0
        private(set) var isFinished = false

        init() throws {
            url = FileManager.default.temporaryDirectory.appendingPathComponent("Korpora part \(UUID().uuidString).xml")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            handle = try FileHandle(forWritingTo: url)
        }

        deinit {
            try? handle.close()
            try? FileManager.default.removeItem(at: url)
        }

        var crc: UInt32 { crcState ^ 0xFFFF_FFFF }

        func write(_ text: String) throws {
            let data = Data(text.utf8)
            crcState = StoredZip.crcUpdate(crcState, data)
            size += data.count
            try output(deflater.process(data))
        }

        func finish() throws {
            guard !isFinished else { return }
            isFinished = true
            try output(deflater.finish())
            try handle.close()
        }

        func entry(_ name: String) -> StoredZip.Entry {
            .deflatedFile(name, url, crc: crc, size: size, compressedSize: compressedSize)
        }

        private func output(_ data: Data) throws {
            compressedSize += data.count
            try handle.write(contentsOf: data)
        }
    }

    // MARK: Parts

    fileprivate static let header = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n"
    fileprivate static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let relationships = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let packageRelationships = "http://schemas.openxmlformats.org/package/2006/relationships"

    private static func contentTypes(_ count: Int, properties: Bool, sharedStrings: Bool) -> String {
        header + #"<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">"#
            + #"<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>"#
            + #"<Default Extension="xml" ContentType="application/xml"/>"#
            + #"<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>"#
            + #"<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>"#
            + (properties
                ? #"<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>"#
                    + #"<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>"#
                : "")
            + (1...max(count, 1)).map {
                #"<Override PartName="/xl/worksheets/sheet\#($0).xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>"#
            }.joined()
            + (sharedStrings
                ? #"<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>"#
                : "")
            + "</Types>"
    }

    private static func rootRelationships(properties: Bool) -> String {
        header + #"<Relationships xmlns="\#(packageRelationships)">"#
            + #"<Relationship Id="rId1" Type="\#(relationships)/officeDocument" Target="xl/workbook.xml"/>"#
            + (properties
                ? #"<Relationship Id="rId2" Type="\#(packageRelationships)/metadata/core-properties" Target="docProps/core.xml"/>"#
                    + #"<Relationship Id="rId3" Type="\#(relationships)/extended-properties" Target="docProps/app.xml"/>"#
                : "")
            + "</Relationships>"
    }

    /// Title, Comments (the source), Author and Created, as Excel's File > Properties shows them.
    private static func coreProperties(_ properties: Properties) -> String {
        let created = ISO8601DateFormatter().string(from: properties.created)
        return header
            + #"<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" "#
            + #"xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" "#
            + #"xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">"#
            + "<dc:title>\(escape(properties.title))</dc:title>"
            + "<dc:description>\(escape(properties.description))</dc:description>"
            + "<dc:creator>Korpora</dc:creator>"
            + #"<dcterms:created xsi:type="dcterms:W3CDTF">\#(created)</dcterms:created>"#
            + "</cp:coreProperties>"
    }

    private static let appProperties = header
        + #"<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">"#
        + "<Application>Korpora</Application></Properties>"

    private static func workbook(_ names: [String]) -> String {
        header + #"<workbook xmlns="\#(main)" xmlns:r="\#(relationships)"><sheets>"#
            + names.enumerated().map { #"<sheet name="\#(escape($1))" sheetId="\#($0 + 1)" r:id="rId\#($0 + 1)"/>"# }.joined()
            + "</sheets></workbook>"
    }

    private static func workbookRelationships(_ count: Int, sharedStrings: Bool) -> String {
        header + #"<Relationships xmlns="\#(packageRelationships)">"#
            + (1...max(count, 1)).map {
                #"<Relationship Id="rId\#($0)" Type="\#(relationships)/worksheet" Target="worksheets/sheet\#($0).xml"/>"#
            }.joined()
            + #"<Relationship Id="rId\#(count + 1)" Type="\#(relationships)/styles" Target="styles.xml"/>"#
            + (sharedStrings
                ? #"<Relationship Id="rId\#(count + 2)" Type="\#(relationships)/sharedStrings" Target="sharedStrings.xml"/>"#
                : "")
            + "</Relationships>"
    }

    /// Cell formats: 0 plain, 1 bold and centred (the headings), 2-4 aligned left, centre, right (`Alignment.style`).
    private static let styles = header + #"<styleSheet xmlns="\#(main)">"#
        + #"<fonts count="2"><font><sz val="12"/><name val="Calibri"/></font><font><b/><sz val="12"/><name val="Calibri"/></font></fonts>"#
        + #"<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>"#
        + #"<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>"#
        + #"<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>"#
        + #"<cellXfs count="5"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>"#
        + #"<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1" applyAlignment="1"><alignment horizontal="center"/></xf>"#
        + ["left", "center", "right"].map {
            #"<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment horizontal="\#($0)"/></xf>"#
        }.joined()
        + "</cellXfs>"
        + "</styleSheet>"

    private static func worksheet(_ sheet: Sheet, strings: SharedStrings) throws -> String {
        header + #"<worksheet xmlns="\#(main)">"# + columns(widths(sheet.rows)) + "<sheetData>"
            + (try sheet.rows.enumerated().map {
                try row($1, index: $0, alignments: sheet.alignments, header: sheet.hasHeader, strings: strings)
            }.joined())
            + "</sheetData></worksheet>"
    }

    /// Row `index` (from 0; the first is the headings, bold and centred, when there are some; the others aligned as
    /// `alignments` says); rich text goes to `strings`.
    fileprivate static func row(_ cells: [Cell], index: Int, alignments: [Alignment?] = [], header: Bool = true,
                                strings: SharedStrings) throws -> String {
        let r = index + 1
        var xml = #"<row r="\#(r)">"#
        for (columnIndex, cell) in cells.enumerated() {
            let reference = column(columnIndex) + String(r)
            let alignment = alignments.indices.contains(columnIndex) ? alignments[columnIndex] : nil
            let style = index == 0 && header ? #" s="1""# : alignment.map { #" s="\#($0.style)""# } ?? ""
            switch cell {
            case .text(let text):
                guard !text.isEmpty else { continue }
                xml += #"<c r="\#(reference)"\#(style) t="inlineStr"><is><t xml:space="preserve">\#(escape(text))</t></is></c>"#
            case .number(let value):
                guard value.isFinite else { continue }
                xml += #"<c r="\#(reference)"\#(style)><v>\#(number(value))</v></c>"#
            case .rich(let runs):
                guard runs.contains(where: { !$0.text.isEmpty }) else { continue }
                var entry = ""
                for run in runs where !run.text.isEmpty {
                    // A run's own font has to say everything, or Excel falls back to its default for the rest.
                    // In the order Excel writes them: b, sz, color, rFont.
                    entry += "<r><rPr>" + (run.bold ? "<b/>" : "") + #"<sz val="12"/>"#
                        + (run.color.map { #"<color rgb="FF\#($0)"/>"# } ?? "")
                        + #"<rFont val="Calibri"/></rPr><t xml:space="preserve">\#(escape(run.text))</t></r>"#
                }
                xml += #"<c r="\#(reference)"\#(style) t="s"><v>\#(try strings.add(entry))</v></c>"#
            }
        }
        return xml + "</row>"
    }

    // MARK: Pieces

    /// Each column as wide as its longest value (in characters, as Excel counts width), within reason.
    static func widths(_ rows: [[Cell]]) -> [Int] {
        let count = rows.map(\.count).max() ?? 0
        var widths = [Int](repeating: 6, count: count)
        for row in rows.prefix(5_000) {
            for (index, cell) in row.enumerated() {
                let length: Int
                switch cell {
                case .text(let text): length = text.count
                case .number(let value): length = number(value).count
                case .rich(let runs): length = runs.reduce(0) { $0 + $1.text.count }
                }
                widths[index] = max(widths[index], min(length + 2, 60))
            }
        }
        return widths
    }

    fileprivate static func columns(_ widths: [Int]) -> String {
        guard !widths.isEmpty else { return "" }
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

/// A ZIP archive for an .xlsx package, with nothing to link against: entries deflated (method 8) with Apple's
/// Compression framework, whose ZLIB is raw DEFLATE as ZIP has it. An entry is data in memory (deflated here), or a
/// file already deflated whose checksum and sizes are known (copied in pieces, never loaded whole). Without ZIP64, so
/// each entry and the whole archive stay under 4 GB.
enum StoredZip {
    enum Entry {
        case data(String, Data)
        case deflatedFile(String, URL, crc: UInt32, size: Int, compressedSize: Int)
    }

    struct TooLarge: LocalizedError {
        var errorDescription: String? { "The file would be larger than 4 GB. Export it as CSV or tab-separated text instead." }
    }

    static func archive(_ files: [(name: String, data: Data)]) -> Data {
        var archive = Data()
        try? write(files.map { .data($0.name, $0.data) }) { archive.append($0) }
        return archive
    }

    static func write(_ entries: [Entry], to sink: (Data) throws -> Void) throws {
        var offset = 0
        var central = Data()
        func put(_ data: Data) throws {
            try sink(data)
            offset += data.count
        }
        // 1 January 1980, the earliest MS-DOS date.
        let time: UInt16 = 0, date: UInt16 = (1 << 5) | 1
        for entry in entries {
            let name: String, crc: UInt32, size: Int, compressedSize: Int
            var deflated: Data?
            switch entry {
            case .data(let entryName, let data):
                let compressed = Deflater.deflate(data)
                deflated = compressed
                (name, crc, size, compressedSize) = (entryName, crc32(data), data.count, compressed.count)
            case .deflatedFile(let entryName, _, let fileCRC, let fileSize, let fileCompressed):
                (name, crc, size, compressedSize) = (entryName, fileCRC, fileSize, fileCompressed)
            }
            guard size < Int(UInt32.max), compressedSize < Int(UInt32.max), offset < Int(UInt32.max) else { throw TooLarge() }
            let nameBytes = Data(name.utf8)
            let start = UInt32(offset)
            func header(_ data: inout Data) {
                data.append(le16(0x0800)); data.append(le16(8))
                data.append(le16(time)); data.append(le16(date))
                data.append(le32(crc)); data.append(le32(UInt32(compressedSize))); data.append(le32(UInt32(size)))
                data.append(le16(UInt16(nameBytes.count))); data.append(le16(0))
            }
            var local = Data()
            local.append(le32(0x0403_4B50)); local.append(le16(20))
            header(&local)
            local.append(nameBytes)
            try put(local)
            switch entry {
            case .data:
                try put(deflated ?? Data())
            case .deflatedFile(_, let url, _, _, _):
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty { try put(chunk) }
            }

            central.append(le32(0x0201_4B50)); central.append(le16(20)); central.append(le16(20))
            header(&central)
            central.append(le16(0)); central.append(le16(0)); central.append(le16(0)); central.append(le32(0))
            central.append(le32(start))
            central.append(nameBytes)
        }
        guard offset < Int(UInt32.max) else { throw TooLarge() }
        let centralOffset = UInt32(offset)
        try put(central)
        var end = Data()
        end.append(le32(0x0605_4B50))
        end.append(le16(0)); end.append(le16(0))
        end.append(le16(UInt16(entries.count))); end.append(le16(UInt16(entries.count)))
        end.append(le32(UInt32(central.count))); end.append(le32(centralOffset))
        end.append(le16(0))
        try put(end)
    }

    private static let table: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static let crcStart: UInt32 = 0xFFFF_FFFF

    /// The running state of a CRC-32 after `data`; the checksum is the last state `^ 0xFFFFFFFF`.
    static func crcUpdate(_ state: UInt32, _ data: Data) -> UInt32 {
        var crc = state
        data.withUnsafeBytes { buffer in
            for byte in buffer { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        }
        return crc
    }

    static func crc32(_ data: Data) -> UInt32 { crcUpdate(crcStart, data) ^ 0xFFFF_FFFF }

    private static func le16(_ value: UInt16) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    private static func le32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
}

/// Raw DEFLATE (RFC 1951) a piece at a time, with the Compression framework's streaming API.
final class Deflater {
    private let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
    private let bufferSize = 1 << 16
    private let buffer: UnsafeMutablePointer<UInt8>
    private var open = false

    init() {
        buffer = .allocate(capacity: bufferSize)
        open = compression_stream_init(stream, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK
    }

    deinit {
        if open { compression_stream_destroy(stream) }
        stream.deallocate()
        buffer.deallocate()
    }

    /// The deflated bytes `data` makes ready (possibly none yet).
    func process(_ data: Data) -> Data { run(data, finalize: false) }

    /// The rest, ending the stream.
    func finish() -> Data { run(Data(), finalize: true) }

    /// All of `data`, deflated.
    static func deflate(_ data: Data) -> Data {
        let deflater = Deflater()
        return deflater.process(data) + deflater.finish()
    }

    private func run(_ data: Data, finalize: Bool) -> Data {
        guard open else { return Data() }
        var output = Data()
        data.withUnsafeBytes { (input: UnsafeRawBufferPointer) in
            stream.pointee.src_ptr = input.bindMemory(to: UInt8.self).baseAddress ?? UnsafePointer(buffer)
            stream.pointee.src_size = input.count
            while true {
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = bufferSize
                let status = compression_stream_process(stream, finalize ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
                output.append(buffer, count: bufferSize - stream.pointee.dst_size)
                if status == COMPRESSION_STATUS_END || status == COMPRESSION_STATUS_ERROR { break }
                // Not finalizing: done once the input is used and the output buffer wasn't filled.
                if !finalize, stream.pointee.src_size == 0, stream.pointee.dst_size > 0 { break }
            }
        }
        return output
    }
}
