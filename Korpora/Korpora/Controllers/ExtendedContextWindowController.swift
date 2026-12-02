import Cocoa
import KorporaEngine

/// KonText's own "concordance detail" view (Phase 6.6): much wider context
/// than the table row shows, for one specific hit, with the match itself
/// bolded/accent-colored so it stays easy to find in a long passage.
///
/// A plain non-modal window (`show(_:)` on `ConcordanceViewController`'s
/// existing disposable-auxiliary-window pattern - same as Collocations/
/// Frequency), not a sheet - a sheet can only ever have one open per
/// parent window, which can't support "more than one Extended Context
/// visible at once" (`AppSettings.allowMultipleExtendedContexts`). Shows
/// which hit it's for (corpus/document/sentence - see
/// `ConcordanceDocument.ExtendedContextInfo`) since, once several of
/// these can be open side by side, nothing else on screen says which
/// window belongs to which line.
final class ExtendedContextWindowController: NSWindowController {
    convenience init(info: ConcordanceDocument.ExtendedContextInfo, before: String, match: String, after: String,
                     matchNodes: [Int?] = [], source: AnalysisSource? = nil, language: String? = nil) {
        let viewController = ExtendedContextDetailViewController(
            info: info, before: before, match: match, after: after, matchNodes: matchNodes, source: source,
            language: language)
        let window = NSWindow(contentViewController: viewController)
        window.setContentSize(NSSize(width: 520, height: 340))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.title = source?.title("Extended Context") ?? "Extended Context"
        self.init(window: window)
        source?.onNameChange { [weak window] in window?.title = source?.title("Extended Context") ?? "Extended Context" }
    }
}

final class ExtendedContextDetailViewController: NSViewController, ResultsExporting {
    private let info: ConcordanceDocument.ExtendedContextInfo
    let attributedText: NSAttributedString
    /// Where the hit comes from (nil: from no concordance, as in tests).
    private let origin: AnalysisSource?

    init(info: ConcordanceDocument.ExtendedContextInfo, before: String, match: String, after: String,
         matchNodes: [Int?], source: AnalysisSource?, language: String? = nil) {
        origin = source
        self.info = info
        attributedText = Self.makeAttributedString(
            before: before, match: match, after: after, matchNodes: matchNodes, language: language)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 340))

        let headerStack: NSView
        if let origin {
            headerStack = AnalysisSourceHeaderView(source: origin, details: info.detailLines)
        } else {
            let stack = NSStackView()
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 2
            for line in info.headerLines {
                let label = NSTextField(labelWithString: line)
                label.font = .systemFont(ofSize: 11)
                label.textColor = .secondaryLabelColor
                stack.addArrangedSubview(label)
            }
            headerStack = stack
        }

        // `.scrollableTextView()` - not a hand-assembled NSScrollView +
        // NSTextView pair - already wires up wrapping/resizing correctly
        // for a plain "scrollable block of text" use like this one.
        let scrollView = NSTextView.scrollableTextView()
        let textView = scrollView.documentView as! NSTextView
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.textStorage?.setAttributedString(attributedText)
        scrollView.borderType = .bezelBorder

        let views: [NSView] = [headerStack, scrollView]
        for v in views {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            headerStack.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            headerStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            headerStack.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -16),

            scrollView.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
        ])

        view = root
        preferredContentSize = NSSize(width: 520, height: 340)
    }

    /// File > Print… (see `WindowPrinting`): the passage.
    @objc func printWindowContents(_ sender: Any?) {
        // A copy laid out for the page: the window's own text view is as wide
        // as the window, and can't carry a page header.
        let page = PrintableTextView.laidOut(attributedText, width: 468)
        let header = origin?.printHeader("Extended Context", details: info.detailLines)
            ?? PrintHeader.attributed(info.headerLines)
        WindowPrinting.run(page, jobTitle: view.window?.title ?? "Extended Context", header: header, in: view.window)
    }

    /// Where the passage comes from, for an export.
    var sourceLines: [AnalysisSource.Line] {
        origin?.allLines(info.detailLines) ?? [.init(label: "Corpus", value: info.corpusName)] + info.detailLines
    }

    /// File > Export… (`ResultsExporting`): the passage as plain text, RTF or Word, the match and its nodes in their
    /// colours (not in plain text), after where it comes from; RTF and Word also carry that in their own properties.
    @objc func exportResults(_ sender: Any?) {
        let window = view.window
        let lines = sourceLines
        let text = attributedText
        let title = origin?.title("Extended Context") ?? "Extended Context"
        ExportPanel.run(in: window, suggestedName: "Extended Context", formats: ExportFormatOption.text,
                        formatDefaultsKey: "ExportTextFormat") { choice in
            do {
                let data = try PassageExporter.data(text, format: choice.format, title: title,
                                                    source: choice.includeSource ? lines : [], metadata: lines)
                try data.write(to: choice.url, options: .atomic)
                ExportMetadata.write(lines, to: choice.url)
            } catch {
                ExportPanel.showError(error, in: window)
            }
        }
    }

    private static func makeAttributedString(
        before: String, match: String, after: String, matchNodes: [Int?], language: String?
    ) -> NSAttributedString {
        let result = NSMutableAttributedString()
        if !before.isEmpty {
            result.append(KWICCellView.styledText(before, bold: false, color: .labelColor, language: language))
            result.append(NSAttributedString(string: " ", attributes: [.font: AppSettings.shared.resultsFont]))
        }
        result.append(KWICCellView.styledMatch(match, nodes: matchNodes, language: language))
        if !after.isEmpty {
            result.append(NSAttributedString(string: " ", attributes: [.font: AppSettings.shared.resultsFont]))
            result.append(KWICCellView.styledText(after, bold: false, color: .labelColor, language: language))
        }
        return result
    }
}
