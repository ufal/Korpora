import Cocoa

/// Above the results of an analysis window: which concordance they are from (with a button that brings it forward),
/// then the corpus, query and hits as they were, then what the window shows (`AnalysisSource`). Small, secondary,
/// selectable text, like the Extended Context window's header.
final class AnalysisSourceHeaderView: NSView {
    private let source: AnalysisSource
    private let details: [AnalysisSource.Line]
    private let nameLabel = AnalysisSourceHeaderView.label("")
    let showButton = NSButton(title: "Show Concordance", target: nil, action: nil)

    init(source: AnalysisSource, details: [AnalysisSource.Line] = []) {
        self.source = source
        self.details = details
        super.init(frame: .zero)
        showButton.bezelStyle = .inline
        showButton.controlSize = .small
        showButton.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        showButton.target = self
        showButton.action = #selector(showConcordance(_:))
        showButton.toolTip = "Bring the concordance these results come from to the front"
        let first = NSStackView(views: [nameLabel, showButton])
        first.spacing = 8
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [first] + (source.lines + details).map { Self.label($0.text) })
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        refresh()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The lines as shown (tests read them).
    var shownLines: [String] { [nameLabel.stringValue] + (source.lines + details).map(\.text) }

    /// The concordance's name now, and whether it is still open to be shown.
    func refresh() {
        nameLabel.stringValue = AnalysisSource.Line(label: "Concordance", value: source.concordanceName).text
        showButton.isEnabled = source.concordanceIsOpen
        showButton.toolTip = source.concordanceIsOpen
            ? "Bring the concordance these results come from to the front"
            : "The concordance is no longer open"
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        // Whether the concordance is still open can change while this window is in the background.
        NotificationCenter.default.addObserver(self, selector: #selector(windowBecameKey(_:)),
                                               name: NSWindow.didBecomeKeyNotification, object: window)
    }

    @objc private func windowBecameKey(_ notification: Notification) { refresh() }

    @objc private func showConcordance(_ sender: Any?) {
        refresh()
        guard source.concordanceIsOpen else { NSSound.beep(); return }
        source.showConcordance()
    }

    private static func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.isSelectable = true
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }
}
