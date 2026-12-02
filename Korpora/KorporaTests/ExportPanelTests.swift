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
        let accessory = ExportAccessoryView(panel: panel, format: .tabSeparated, inlineAttributes: nil)
        #expect(accessory.format == .tabSeparated)
        #expect(panel.allowedContentTypes == [.tabSeparatedText])
        accessory.formatPopUp.selectItem(at: 0)
        _ = accessory.formatPopUp.sendAction(accessory.formatPopUp.action, to: accessory.formatPopUp.target)
        #expect(accessory.format == .commaSeparated)
        #expect(panel.allowedContentTypes == [.commaSeparatedText])
    }

    @Test func theInlineAttributesCheckboxIsForTheConcordanceOnly() {
        let table = ExportAccessoryView(panel: NSSavePanel(), format: .commaSeparated, inlineAttributes: nil)
        #expect(table.inlineCheckbox.isHidden)
        #expect(!table.includeInlineAttributes)
        let concordance = ExportAccessoryView(panel: NSSavePanel(), format: .commaSeparated, inlineAttributes: true)
        #expect(!concordance.inlineCheckbox.isHidden)
        #expect(concordance.includeInlineAttributes)
    }

    @Test func theLastFormatIsRemembered() {
        let before = UserDefaults.standard.string(forKey: ExportPanel.formatDefaultsKey)
        defer { UserDefaults.standard.set(before, forKey: ExportPanel.formatDefaultsKey) }
        ExportPanel.lastFormat = .tabSeparated
        #expect(ExportPanel.lastFormat == .tabSeparated)
        ExportPanel.lastFormat = .commaSeparated
        #expect(ExportPanel.lastFormat == .commaSeparated)
    }
}
