import Cocoa
import UniformTypeIdentifiers

/// File > Export… (⌘E) in every window of results: concordance, frequencies, collocations, extended context. Each
/// implements `exportResults(_:)`, so the one menu item reaches whichever window is key (the responder chain), and is
/// disabled where there is nothing to export. Export writes a copy in another format; Save keeps the concordance
/// document itself (docs/project-plan.md, "Save and Export").
@objc protocol ResultsExporting {
    func exportResults(_ sender: Any?)
}

/// One choice of the Format pop-up.
struct ExportFormatOption: Equatable {
    let title: String
    let contentType: UTType
    /// For remembering the last choice.
    let key: String

    static let csv = ExportFormatOption(title: "CSV (Comma-Separated)", contentType: .commaSeparatedText, key: "csv")
    static let tsv = ExportFormatOption(title: "Tab-Separated Text", contentType: .tabSeparatedText, key: "tsv")
    static let plainText = ExportFormatOption(title: "Plain Text", contentType: .plainText, key: "txt")
    static let rtf = ExportFormatOption(title: "Rich Text (RTF)", contentType: .rtf, key: "rtf")
    static let xlsx = ExportFormatOption(
        title: "Excel Workbook (.xlsx)",
        contentType: UTType("org.openxmlformats.spreadsheetml.sheet") ?? UTType(filenameExtension: "xlsx") ?? .data,
        key: "xlsx")
    static let docx = ExportFormatOption(
        title: "Word (.docx)",
        contentType: UTType("org.openxmlformats.wordprocessingml.document") ?? UTType(filenameExtension: "docx") ?? .data,
        key: "docx")

    /// The formats of a table of results. In a workbook the source information is a sheet of its own, so the table
    /// stays as it is for other programs; Numbers and LibreOffice open it too.
    static let tables: [ExportFormatOption] = [.csv, .tsv, .xlsx]
    /// The formats of a concordance: written a chunk at a time, millions of lines (more than a workbook holds).
    static let concordance: [ExportFormatOption] = [.csv, .tsv]
    /// The formats of a passage of text (Extended Context). Pages opens RTF and Word; it has no format of its own
    /// that another app can write.
    static let text: [ExportFormatOption] = [.plainText, .rtf, .docx]
}

extension ConcordanceExportFormat {
    init(_ option: ExportFormatOption) {
        self = option == .tsv ? .tabSeparated : .commaSeparated
    }
}

/// The save panel of File > Export…: where, and in which format (a Format pop-up that sets the name's extension),
/// whether to put the source information in the file, and for a concordance whether to include the inline attributes.
@MainActor
enum ExportPanel {
    struct Choice {
        let url: URL
        let format: ExportFormatOption
        let includeInlineAttributes: Bool
        let includeSource: Bool
    }

    static let includeSourceDefaultsKey = "ExportIncludesSource"

    /// The source information goes into the file unless the user turned it off last time.
    static var includesSource: Bool {
        get { UserDefaults.standard.object(forKey: includeSourceDefaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: includeSourceDefaultsKey) }
    }

    /// The format chosen last time from `formats` (remembered per kind of export), else the first.
    static func lastFormat(of formats: [ExportFormatOption], defaultsKey: String) -> ExportFormatOption {
        let key = UserDefaults.standard.string(forKey: defaultsKey)
        return formats.first { $0.key == key } ?? formats[0]
    }

    /// Asks where to save and in which format, then calls `completion` (not when cancelled).
    /// `inlineAttributes`: the checkbox's first state, or nil for no checkbox.
    static func run(in window: NSWindow?, suggestedName: String, formats: [ExportFormatOption] = ExportFormatOption.tables,
                    formatDefaultsKey: String = "ExportFormat", inlineAttributes: Bool? = nil,
                    completion: @escaping (Choice) -> Void) {
        let panel = NSSavePanel()
        let accessory = ExportAccessoryView(
            panel: panel, formats: formats, format: lastFormat(of: formats, defaultsKey: formatDefaultsKey),
            includeSource: includesSource, inlineAttributes: inlineAttributes)
        panel.accessoryView = accessory
        panel.nameFieldStringValue = suggestedName
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            UserDefaults.standard.set(accessory.format.key, forKey: formatDefaultsKey)
            includesSource = accessory.includeSource
            completion(Choice(url: url, format: accessory.format, includeInlineAttributes: accessory.includeInlineAttributes,
                              includeSource: accessory.includeSource))
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: finish) } else { finish(panel.runModal()) }
    }

    /// A table of results: asks, then writes it in one go (the tables are small enough) with the source - rows above
    /// a CSV or tab-separated table, a sheet of its own in a workbook, when chosen - and the source into the file's
    /// metadata.
    static func runTable(in window: NSWindow?, suggestedName: String, source: [AnalysisSource.Line],
                         table: @escaping () -> TableExporter.ExportTable) {
        run(in: window, suggestedName: suggestedName) { choice in
            do {
                try data(table(), name: suggestedName, format: choice.format,
                         source: choice.includeSource ? source : []).write(to: choice.url, options: .atomic)
                ExportMetadata.write(source, to: choice.url)
            } catch {
                showError(error, in: window)
            }
        }
    }

    /// The file's contents for a table: `source` empty leaves the source out.
    static func data(_ table: TableExporter.ExportTable, name: String, format: ExportFormatOption,
                     source: [AnalysisSource.Line]) throws -> Data {
        if format == .xlsx {
            return try XLSXWriter.data([table.sheet(named: name)] + (source.isEmpty ? [] : [TableExporter.sourceSheet(source)]))
        }
        let text = ConcordanceExportFormat(format)
        return Data((TableExporter.sourceRows(source, format: text) + table.text(text)).utf8)
    }

    static func showError(_ error: Error, in window: NSWindow?) {
        if let window { NSAlert(error: error).beginSheetModal(for: window) } else { NSAlert(error: error).runModal() }
    }
}

/// The source of an export in the file's own metadata, whatever is in the file: Finder's Get Info shows it as
/// "Where from" (`kMDItemWhereFroms`, one entry a line), and Spotlight finds it there and in the comment
/// (`kMDItemFinderComment`; Finder's own Comments box may not show it - Finder keeps those itself). Extended
/// attributes stay with the file on the Mac, but not every copy elsewhere (mail, some archivers, git) keeps them.
enum ExportMetadata {
    static func write(_ lines: [AnalysisSource.Line], to url: URL) {
        guard !lines.isEmpty else { return }
        let texts = lines.map(\.text)
        set("com.apple.metadata:kMDItemWhereFroms", texts, on: url)
        set("com.apple.metadata:kMDItemFinderComment", texts.joined(separator: "\n"), on: url)
    }

    /// The source lines as written (tests read them back).
    static func whereFroms(of url: URL) -> [String]? {
        let name = "com.apple.metadata:kMDItemWhereFroms"
        let size = getxattr(url.path, name, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(url.path, name, $0.baseAddress, size, 0, 0) }
        guard read == size else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String]
    }

    private static func set(_ name: String, _ value: Any, on url: URL) {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0) else { return }
        _ = data.withUnsafeBytes { setxattr(url.path, name, $0.baseAddress, data.count, 0, 0) }
    }
}

/// The Format pop-up, the Include Source Information checkbox and, for a concordance, Include Inline Attributes,
/// under the save panel.
final class ExportAccessoryView: NSView {
    private weak var panel: NSSavePanel?
    private let formats: [ExportFormatOption]
    let formatPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let sourceCheckbox = NSButton(checkboxWithTitle: "Include Source Information", target: nil, action: nil)
    let inlineCheckbox = NSButton(checkboxWithTitle: "Include Inline Attributes", target: nil, action: nil)

    var format: ExportFormatOption { formats[max(formatPopUp.indexOfSelectedItem, 0)] }
    var includeSource: Bool { sourceCheckbox.state == .on }
    var includeInlineAttributes: Bool { !inlineCheckbox.isHidden && inlineCheckbox.state == .on }

    init(panel: NSSavePanel, formats: [ExportFormatOption], format: ExportFormatOption, includeSource: Bool,
         inlineAttributes: Bool?) {
        self.panel = panel
        self.formats = formats
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: "Format:")
        formatPopUp.addItems(withTitles: formats.map(\.title))
        formatPopUp.selectItem(at: formats.firstIndex(of: format) ?? 0)
        formatPopUp.target = self
        formatPopUp.action = #selector(formatChanged(_:))
        sourceCheckbox.state = includeSource ? .on : .off
        sourceCheckbox.toolTip = "The concordance, corpus, query and hits, at the top of the file. "
            + "They are in the file\u{2019}s Get Info (\u{201C}Where from\u{201D}) either way."
        inlineCheckbox.state = inlineAttributes == true ? .on : .off
        inlineCheckbox.isHidden = inlineAttributes == nil

        let formatRow = NSStackView(views: [label, formatPopUp])
        formatRow.spacing = 8
        let stack = NSStackView(views: [formatRow, sourceCheckbox, inlineCheckbox])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -20),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
        panel.allowedContentTypes = [self.format.contentType]
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The panel changes the name's extension to the format's.
    @objc private func formatChanged(_ sender: Any?) {
        panel?.allowedContentTypes = [format.contentType]
    }
}

extension ConcordanceViewController: ResultsExporting {}
extension FrequencyViewController: ResultsExporting {}
