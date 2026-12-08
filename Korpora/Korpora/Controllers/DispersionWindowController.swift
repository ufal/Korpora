import Cocoa

/// Where the hits of the current search fall across the corpus
/// (`DispersionView`). A disposable snapshot window like Collocations and
/// Frequencies: re-run it from the toolbar to refresh it.
final class DispersionWindowController: NSWindowController {
    convenience init(query: String, distribution: HitDistribution, source: AnalysisSource? = nil) {
        let shown = query.count > 48 ? query.prefix(47) + "\u{2026}" : Substring(query)
        let kind = query.isEmpty ? "Dispersion" : "Dispersion: \(shown)"
        let viewController = DispersionViewController(distribution: distribution, source: source, kind: kind)
        let window = NSWindow(contentViewController: viewController)
        window.setContentSize(NSSize(width: 640, height: 340))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.tabbingMode = .disallowed // an auxiliary window, of one concordance (docs/windows-and-tabs.md)
        window.contentMinSize = NSSize(width: 360, height: 240)
        window.title = source?.title(kind) ?? kind
        self.init(window: window)
        source?.onNameChange { [weak window] in window?.title = source?.title(kind) ?? kind }
    }
}

private final class DispersionViewController: NSViewController {
    private let distribution: HitDistribution
    /// Where the hits come from (nil: from no concordance, as in tests).
    private let origin: AnalysisSource?
    private let kind: String
    private let plot = DispersionView()
    private let summary = NSTextField(wrappingLabelWithString: "")

    init(distribution: HitDistribution, source: AnalysisSource?, kind: String) {
        origin = source
        self.kind = kind
        self.distribution = distribution
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// File > Print… (see `WindowPrinting`): the plot.
    @objc func printWindowContents(_ sender: Any?) {
        WindowPrinting.run(plot, jobTitle: view.window?.title ?? "Dispersion",
                           header: origin?.printHeader(kind, details: [.init(label: "Dispersion", value: distribution.summary)])
                               ?? PrintHeader.attributed([kind, distribution.summary]), in: view.window)
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 340))
        root.autoresizingMask = [.width, .height]
        plot.counts = distribution.counts
        plot.corpusSize = distribution.corpusSize
        summary.stringValue = distribution.summary
        summary.font = .systemFont(ofSize: 11)
        summary.textColor = .secondaryLabelColor
        summary.maximumNumberOfLines = 2
        for view in [summary, plot] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        var top = root.topAnchor
        if let origin {
            let header = AnalysisSourceHeaderView(source: origin)
            header.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(header)
            NSLayoutConstraint.activate([
                header.topAnchor.constraint(equalTo: root.topAnchor, constant: 10),
                header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
                header.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -16),
            ])
            top = header.bottomAnchor
        }
        NSLayoutConstraint.activate([
            summary.topAnchor.constraint(equalTo: top, constant: origin == nil ? 10 : 6),
            summary.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            summary.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            plot.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 4),
            plot.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            plot.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            plot.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])
        view = root
    }
}
