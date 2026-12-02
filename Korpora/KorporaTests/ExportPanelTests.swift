import Cocoa
import Testing
import UniformTypeIdentifiers
@testable import Korpora

/// File > Save… and Export…: Save keeps the concordance document; one Export… writes any window of results as CSV or
/// tab-separated text, with the format chosen in the panel (docs/project-plan.md, "Save and Export").
@MainActor @Suite(.serialized) struct ExportPanelTests {
    private func fileMenu() throws -> NSMenu {
        let menu = try #require(NSApp.mainMenu)
        return try #require(menu.items.first { $0.submenu?.title == "File" }?.submenu)
    }

    @Test func oneExportForEveryWindowOfResults() throws {
        let items = try fileMenu().items
        let exports = items.filter { $0.title.hasPrefix("Export") }
        #expect(exports.map(\.title) == ["Export…"])
        #expect(exports.first?.action == #selector(ResultsExporting.exportResults(_:)))
        #expect(exports.first?.keyEquivalent == "e")
        // Every window of results answers it.
        #expect(ConcordanceViewController.instancesRespond(to: #selector(ResultsExporting.exportResults(_:))))
        #expect(FrequencyViewController.instancesRespond(to: #selector(ResultsExporting.exportResults(_:))))
    }

    @Test func theDocumentItemsOfAnAutosavingApp() throws {
        let items = try fileMenu().items
        func item(_ action: Selector) -> NSMenuItem? { items.first { $0.action == action } }
        #expect(item(#selector(NSDocument.save(_:)))?.title == "Save…")
        let duplicate = try #require(item(#selector(NSDocument.duplicate(_:))))
        #expect(duplicate.keyEquivalent.lowercased() == "s" && duplicate.keyEquivalentModifierMask == [.command, .shift])
        let saveAs = try #require(item(#selector(NSDocument.saveAs(_:))))
        #expect(saveAs.isAlternate && saveAs.keyEquivalentModifierMask == [.command, .shift, .option])
        #expect(items.firstIndex(of: saveAs) == items.firstIndex(of: duplicate).map { $0 + 1 }, "the ⌥ alternate follows Duplicate")
        #expect(item(#selector(NSDocument.rename(_:))) != nil)
        #expect(item(#selector(NSDocument.move(_:))) != nil)
        #expect(item(#selector(NSDocument.revertToSaved(_:))) != nil)
    }

    @Test func theFormatPopUpSetsTheFileType() {
        let panel = NSSavePanel()
        let accessory = ExportAccessoryView(panel: panel, formats: ExportFormatOption.tables, format: .tsv,
                                            includeSource: true, inlineAttributes: nil)
        #expect(accessory.format == .tsv)
        #expect(panel.allowedContentTypes == [.tabSeparatedText])
        accessory.formatPopUp.selectItem(at: 0)
        _ = accessory.formatPopUp.sendAction(accessory.formatPopUp.action, to: accessory.formatPopUp.target)
        #expect(accessory.format == .csv)
        #expect(panel.allowedContentTypes == [.commaSeparatedText])
        accessory.formatPopUp.selectItem(at: 2)
        _ = accessory.formatPopUp.sendAction(accessory.formatPopUp.action, to: accessory.formatPopUp.target)
        #expect(accessory.format == .xlsx)
        #expect(panel.allowedContentTypes.first?.preferredFilenameExtension == "xlsx")
    }

    @Test func tablesAndConcordancesOfferAWorkbook() {
        #expect(ExportFormatOption.tables == [.csv, .tsv, .xlsx])
        #expect(ExportFormatOption.concordance == [.csv, .tsv, .xlsx])
        #expect(ExportFormatOption.xlsx.maxLines == 1_048_575, "a sheet's rows, less the header")
        #expect(ExportFormatOption.text.map { $0.contentType.preferredFilenameExtension } == ["txt", "rtf", "docx"])
    }

    @Test func theCheckboxes() {
        let table = ExportAccessoryView(panel: NSSavePanel(), formats: ExportFormatOption.tables, format: .csv,
                                        includeSource: true, inlineAttributes: nil)
        #expect(table.inlineCheckbox.isHidden)
        #expect(!table.includeInlineAttributes)
        #expect(table.includeSource)
        table.sourceCheckbox.state = .off
        #expect(!table.includeSource)
        let concordance = ExportAccessoryView(panel: NSSavePanel(), formats: ExportFormatOption.concordance, format: .csv,
                                              includeSource: false, inlineAttributes: true)
        #expect(!concordance.inlineCheckbox.isHidden)
        #expect(concordance.includeInlineAttributes)
        #expect(!concordance.includeSource)
    }

    @Test func theLastFormatIsRememberedPerKindOfExport() {
        let key = "ExportPanelTests-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        #expect(ExportPanel.lastFormat(of: ExportFormatOption.tables, defaultsKey: key) == .csv)
        UserDefaults.standard.set("xlsx", forKey: key)
        #expect(ExportPanel.lastFormat(of: ExportFormatOption.tables, defaultsKey: key) == .xlsx)
        #expect(ExportPanel.lastFormat(of: ExportFormatOption.text, defaultsKey: key) == .plainText, "not one of these: the first")
    }

    @Test func aRememberedWorkbookIsNotChosenForMoreLinesThanItHolds() {
        let key = "ExportPanelTests-\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        UserDefaults.standard.set("xlsx", forKey: key)
        #expect(ExportPanel.lastFormat(of: ExportFormatOption.concordance, defaultsKey: key, lineCount: 1_000) == .xlsx)
        #expect(ExportPanel.lastFormat(of: ExportFormatOption.concordance, defaultsKey: key, lineCount: 2_000_000) == .csv)
    }

    @Test func pickingAWorkbookForTooManyLinesAsksAndLimits() {
        let few = ExportAccessoryView(panel: NSSavePanel(), formats: ExportFormatOption.concordance, format: .xlsx,
                                      includeSource: true, inlineAttributes: nil, lineCount: 1_000)
        #expect(few.lineLimit == nil)
        let many = ExportAccessoryView(panel: NSSavePanel(), formats: ExportFormatOption.concordance, format: .csv,
                                       includeSource: true, inlineAttributes: nil, lineCount: 2_000_000)
        #expect(many.lineLimit == nil, "CSV holds them all")
        many.formatPopUp.selectItem(at: 2)
        #expect(many.lineLimit == 1_048_575)
        let alert = ExportAccessoryView.truncationAlert(format: .xlsx, limit: 1_048_575, lineCount: 2_000_000)
        #expect(alert.messageText == "Export only the first \(1_048_575.formatted()) lines?")
        #expect(alert.informativeText.contains((2_000_000 - 1_048_575).formatted()))
        #expect(alert.buttons.map(\.title) == ["Export First \(1_048_575.formatted())", "Cancel"])
    }

    @Test func sourceInformationIsOnUnlessTurnedOff() {
        let before = UserDefaults.standard.object(forKey: ExportPanel.includeSourceDefaultsKey)
        defer { UserDefaults.standard.set(before, forKey: ExportPanel.includeSourceDefaultsKey) }
        UserDefaults.standard.removeObject(forKey: ExportPanel.includeSourceDefaultsKey)
        #expect(ExportPanel.includesSource)
        ExportPanel.includesSource = false
        #expect(!ExportPanel.includesSource)
    }
}
