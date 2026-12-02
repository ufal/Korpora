import Cocoa
import KorporaEngine

/// Content of the toolbar's Attributes popover - which secondary positional
/// attributes (e.g. "lemma", "tag") to show alongside the primary word text
/// in the KWIC/context columns, and how (see `ConcordanceDocument.
/// setAttributeDisplay`, `KWICFormatter`). Inline and hover are independent
/// per attribute (a checkbox pair each, not one mode for the whole popover)
/// - a user may reasonably want e.g. "tag" always visible inline but
/// "lemma" only on hover, at the same time. Attribute names come from the
/// real corpus (same `Corpus(name:).info()` call `CollocationSheetController`
/// already uses to populate its own attribute picker), not free text - a
/// typo'd name would otherwise throw on every subsequent KWIC refetch (see
/// `ConcordanceHandle.kwicLines` on an unknown attribute name).
final class AttributeDisplayPopoverController: NSViewController {
    var corpusName: String = ""
    /// The primary attribute already shown as each token's main text -
    /// excluded from the row list, since offering it again as a
    /// "secondary" attribute would just duplicate what's already visible.
    var primaryAttribute: String = "form"
    /// What is shown now, for the match, the context and each node of the query; edited here a part at a time
    /// (`target`) and handed back whole by `onApply` (docs/concordance-nodes.md).
    var display = AttributeDisplay()
    /// The tokens of the query, when it has two or more (what a node's own attributes are for); else empty.
    var nodes: [(index: Int, name: String)] = []
    /// Fully-qualified name (e.g. "doc.title") or nil for "None" - see
    /// `ConcordanceDocument.structuralAttributeToShow`. Only one can ever
    /// be shown (there's a single "Doc" column, not one per attribute),
    /// so this is a radio-button choice, not a checklist - see
    /// `populateStructuralRows`.
    var selectedStructuralAttribute: String?
    /// Called with the whole choice each time something is changed (there is no Apply button): shortly after the last
    /// click, and at once when the popover closes.
    var onChange: ((AttributeDisplay, String?) -> Void)?
    private var pendingApply: Task<Void, Never>?

    /// The part of a line the grid below is for.
    private enum Target: Equatable {
        case match, context
        case node(Int)
    }
    private var target: Target = .match
    private let targetPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private let followCheckbox = NSButton(checkboxWithTitle: "Same as the match", target: nil, action: nil)
    /// Said under the Context choice: pando gives attributes for the tokens of the match only.
    private let contextNote = NSTextField(wrappingLabelWithString:
        "pando can\u{2019}t yet give attributes for the words around a hit, so none show there for now. "
        + "What you choose is kept for when it can.")

    private struct Row {
        let attribute: String
        let inlineCheckbox: NSButton
        let tooltipCheckbox: NSButton
    }

    private let rowsStack = NSStackView()
    private let structuralSectionTitle = NSTextField(labelWithString: "Structural:")
    private let structuralRowsStack = NSStackView()
    private let scrollView = NSScrollView()
    private let contentStack = NSStackView()
    private let errorLabel = NSTextField(wrappingLabelWithString: "")
    private var rows: [Row] = []
    /// `attribute` is nil for the "None" radio button.
    private var structuralRadioButtons: [(attribute: String?, button: NSButton)] = []
    private static let width: CGFloat = 320
    /// The scrollable middle section (both attribute lists) never grows
    /// the popover past this height - a real corpus can declare dozens of
    /// positional *and* structural attributes (found via manual testing
    /// 2026-09-08: a ~30-attribute corpus made the un-scrollable popover
    /// grow off the top of the screen entirely), so this caps it and
    /// scrolls instead.
    private static let maxScrollHeight: CGFloat = 320
    /// More structural attributes than this split into two side-by-side
    /// columns rather than one long list - same corpus/manual-testing
    /// motivation as `maxScrollHeight`. Safe to split now that radio
    /// exclusivity is managed explicitly (`structuralRadioTapped`) rather
    /// than relying on AppKit's same-superview grouping, which needed
    /// every button in one literal stack anyway.
    private static let structuralColumnThreshold = 12
    private var scrollHeightConstraint: NSLayoutConstraint!

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 220))

        let title = NSTextField(labelWithString: "Show attributes:")
        title.font = .boldSystemFont(ofSize: 12)

        let headerRow = NSStackView(views: [
            Self.makeSpacer(), Self.makeColumnHeader("Inline"), Self.makeColumnHeader("On Hover"),
        ])
        headerRow.orientation = .horizontal
        headerRow.spacing = 16

        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = 4

        structuralSectionTitle.font = .boldSystemFont(ofSize: 12)

        structuralRowsStack.orientation = .vertical
        structuralRowsStack.alignment = .leading
        structuralRowsStack.spacing = 4

        contentStack.orientation = .vertical
        contentStack.alignment = .leading
        contentStack.spacing = 12
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.addArrangedSubview(headerRow)
        contentStack.addArrangedSubview(rowsStack)
        contentStack.addArrangedSubview(structuralSectionTitle)
        contentStack.addArrangedSubview(structuralRowsStack)

        scrollView.documentView = contentStack
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.drawsBackground = false
        scrollHeightConstraint = scrollView.heightAnchor.constraint(equalToConstant: 0)

        errorLabel.font = .systemFont(ofSize: 11)
        errorLabel.textColor = .systemRed
        errorLabel.isHidden = true

        let editLabel = NSTextField(labelWithString: "Edit for:")
        editLabel.font = .systemFont(ofSize: 11)
        editLabel.textColor = .secondaryLabelColor
        targetPopUp.controlSize = .small
        targetPopUp.target = self
        targetPopUp.action = #selector(targetChanged)
        targetPopUp.addItem(withTitle: "Match")
        targetPopUp.addItem(withTitle: "Context (left and right)")
        for node in nodes {
            targetPopUp.addItem(withTitle: "Node \(node.name)")
            targetPopUp.lastItem?.image = NodeColors.dot(at: node.index)
        }
        followCheckbox.target = self
        followCheckbox.action = #selector(followToggled)
        followCheckbox.controlSize = .small
        followCheckbox.isHidden = true
        let targetRow = NSStackView(views: [editLabel, targetPopUp])
        targetRow.orientation = .horizontal
        targetRow.spacing = 6
        contextNote.font = .systemFont(ofSize: 11)
        contextNote.textColor = .secondaryLabelColor
        contextNote.preferredMaxLayoutWidth = Self.width - 32
        contextNote.isHidden = true
        let targetStack = NSStackView(views: [targetRow, followCheckbox, contextNote])
        targetStack.orientation = .vertical
        targetStack.alignment = .leading
        targetStack.spacing = 6

        let views: [NSView] = [title, targetStack, scrollView, errorLabel]
        for v in views {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            title.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),

            targetStack.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
            targetStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            targetStack.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -16),

            scrollView.topAnchor.constraint(equalTo: targetStack.bottomAnchor, constant: 10),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            scrollHeightConstraint,

            contentStack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),

            errorLabel.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: 12),
            errorLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            errorLabel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),

            errorLabel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
        ])

        view = root
        preferredContentSize = NSSize(width: Self.width, height: 220)

        // Corpus is an actor - even a non-async method call on it needs an
        // async context, so this can't run inline here (see
        // CollocationSheetController.loadView for the same pattern).
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let corpus = try await Engines.default.openCorpus(name: corpusName)
                let info = try await corpus.info()
                populateRows(attributes: info.attributes.filter { $0 != self.primaryAttribute })
                populateStructuralRows(structures: info.structures)
            } catch {
                errorLabel.stringValue = "\(error)"
                errorLabel.isHidden = false
            }
        }
    }

    private static func makeSpacer() -> NSView {
        let spacer = NSView()
        spacer.widthAnchor.constraint(equalToConstant: 90).isActive = true
        return spacer
    }

    private static func makeColumnHeader(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 10)
        label.textColor = .secondaryLabelColor
        label.widthAnchor.constraint(equalToConstant: 70).isActive = true
        return label
    }

    private func populateRows(attributes: [String]) {
        rowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows = []
        if attributes.isEmpty {
            let label = NSTextField(labelWithString: "No other attributes available.")
            label.font = .systemFont(ofSize: 12)
            label.textColor = .secondaryLabelColor
            rowsStack.addArrangedSubview(label)
            return
        }
        for attribute in attributes {
            let nameLabel = NSTextField(labelWithString: attribute)
            nameLabel.font = .systemFont(ofSize: 12)
            nameLabel.widthAnchor.constraint(equalToConstant: 90).isActive = true

            let shown = gridPlacement
            let inlineCheckbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(choiceChanged))
            inlineCheckbox.state = shown.inline.contains(attribute) ? .on : .off
            inlineCheckbox.widthAnchor.constraint(equalToConstant: 70).isActive = true

            let tooltipCheckbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(choiceChanged))
            tooltipCheckbox.state = shown.tooltip.contains(attribute) ? .on : .off

            let row = NSStackView(views: [nameLabel, inlineCheckbox, tooltipCheckbox])
            row.orientation = .horizontal
            row.spacing = 16
            rowsStack.addArrangedSubview(row)
            rows.append(Row(attribute: attribute, inlineCheckbox: inlineCheckbox, tooltipCheckbox: tooltipCheckbox))
        }
        updateGridEnabled()
    }

    // MARK: The part of a line being edited

    /// The part's own lists; nil when it follows the match (never for the match itself).
    private func ownPlacement(_ target: Target) -> AttributePlacement? {
        switch target {
        case .match: return display.match
        case .context: return display.context
        case .node(let index): return display.nodes[index]
        }
    }

    /// What the grid shows for the current part: its own lists, or the match's while it follows the match.
    private var gridPlacement: AttributePlacement { ownPlacement(target) ?? display.match }

    private var follows: Bool { target != .match && followCheckbox.state == .on }

    /// Writes what the grid shows into the current part (or, if it follows the match, clears its own lists).
    private func saveGrid() {
        guard !rows.isEmpty else { return }
        let placement = AttributePlacement(
            inline: rows.filter { $0.inlineCheckbox.state == .on }.map(\.attribute),
            tooltip: rows.filter { $0.tooltipCheckbox.state == .on }.map(\.attribute))
        switch target {
        case .match: display.match = placement
        case .context: display.context = follows ? nil : placement
        case .node(let index): display.nodes[index] = follows ? nil : placement
        }
    }

    private func showTarget() {
        followCheckbox.isHidden = target == .match
        contextNote.isHidden = target != .context
        followCheckbox.state = target != .match && ownPlacement(target) == nil ? .on : .off
        let shown = gridPlacement
        for row in rows {
            row.inlineCheckbox.state = shown.inline.contains(row.attribute) ? .on : .off
            row.tooltipCheckbox.state = shown.tooltip.contains(row.attribute) ? .on : .off
        }
        updateGridEnabled()
        if isViewLoaded { updateScrollHeight() }
    }

    private func updateGridEnabled() {
        for row in rows {
            row.inlineCheckbox.isEnabled = !follows
            row.tooltipCheckbox.isEnabled = !follows
        }
    }

    @objc private func targetChanged() {
        saveGrid()
        let item = targetPopUp.indexOfSelectedItem
        switch item {
        case 0: target = .match
        case 1: target = .context
        default: target = nodes.indices.contains(item - 2) ? .node(nodes[item - 2].index) : .match
        }
        showTarget()
    }

    /// Following the match shows (and keeps) the match's lists, greyed; leaving it starts from them.
    @objc private func followToggled() {
        if follows {
            let shown = display.match
            for row in rows {
                row.inlineCheckbox.state = shown.inline.contains(row.attribute) ? .on : .off
                row.tooltipCheckbox.state = shown.tooltip.contains(row.attribute) ? .on : .off
            }
        }
        updateGridEnabled()
        choiceChanged()
    }

    /// One radio button per structural attribute (e.g. "doc.title",
    /// "doc.author"), plus "None" - unlike positional attributes (a
    /// checklist, since any number can be shown inline/on hover at once),
    /// only one structural attribute can ever be shown (there's a single
    /// "Doc" column), so this is mutually exclusive by nature. Radio
    /// buttons, not a pop-up, per HIG's guidance on presenting a small set
    /// of mutually exclusive options where showing every choice at once
    /// (rather than hiding them behind a menu) helps people scan them.
    /// Exclusivity is managed explicitly in `structuralRadioTapped(_:)`
    /// rather than relying on AppKit's automatic same-superview radio
    /// grouping - that turned out not to kick in here (found via manual
    /// testing 2026-09-08: every button toggled independently, so more
    /// than one could end up checked), most likely because grouping is
    /// tied to a shared, non-nil target/action, and this passed `nil` for
    /// both.
    private func populateStructuralRows(structures: [StructureInfo]) {
        structuralRowsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        structuralRadioButtons = []
        let qualifiedNames = structures.flatMap { structure in
            structure.attributes.map { "\(structure.name).\($0)" }
        }
        if qualifiedNames.isEmpty {
            structuralSectionTitle.isHidden = true
            structuralRowsStack.isHidden = true
        } else {
            structuralSectionTitle.isHidden = false
            structuralRowsStack.isHidden = false
            func makeRadioButton(title: String, attribute: String?) -> NSButton {
                let button = NSButton(
                    radioButtonWithTitle: title, target: self, action: #selector(structuralRadioTapped(_:)))
                button.state = selectedStructuralAttribute == attribute ? .on : .off
                structuralRadioButtons.append((attribute: attribute, button: button))
                return button
            }
            let noneButton = makeRadioButton(title: "None", attribute: nil)
            let attributeButtons = qualifiedNames.map { makeRadioButton(title: $0, attribute: $0) }
            let allButtons = [noneButton] + attributeButtons

            if allButtons.count > Self.structuralColumnThreshold {
                let mid = (allButtons.count + 1) / 2
                let columns = NSStackView(views: [
                    Self.verticalStack(Array(allButtons[..<mid])),
                    Self.verticalStack(Array(allButtons[mid...])),
                ])
                columns.orientation = .horizontal
                columns.alignment = .top
                columns.spacing = 24
                structuralRowsStack.addArrangedSubview(columns)
            } else {
                allButtons.forEach { structuralRowsStack.addArrangedSubview($0) }
            }
        }
        updateScrollHeight()
    }

    private static func verticalStack(_ views: [NSView]) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 4
        return stack
    }

    /// Caps the scrollable section at `maxScrollHeight` and sizes the
    /// popover's own `preferredContentSize` to match - see both
    /// properties' doc comments for why this can't just grow unbounded.
    private func updateScrollHeight() {
        view.layoutSubtreeIfNeeded()
        let naturalHeight = contentStack.fittingSize.height
        let scrollHeight = min(naturalHeight, Self.maxScrollHeight)
        scrollHeightConstraint.constant = scrollHeight
        view.layoutSubtreeIfNeeded()
        preferredContentSize = NSSize(width: Self.width, height: view.fittingSize.height)
    }

    /// Manual radio-group exclusivity - see `populateStructuralRows`'s doc
    /// comment on why this isn't left to AppKit's automatic grouping.
    @objc private func structuralRadioTapped(_ sender: NSButton) {
        for (_, button) in structuralRadioButtons {
            button.state = (button === sender) ? .on : .off
        }
        choiceChanged()
    }

    /// Something was clicked: hand the choice on after a short pause, so a run of clicks makes one change.
    @objc private func choiceChanged() {
        pendingApply?.cancel()
        pendingApply = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.applyNow()
        }
    }

    private func applyNow() {
        pendingApply?.cancel()
        pendingApply = nil
        saveGrid()
        let structural = structuralRadioButtons.first { $0.button.state == .on }?.attribute
        onChange?(display, structural)
    }

    /// Whatever was clicked last and not yet handed on is, when the popover closes.
    override func viewWillDisappear() {
        super.viewWillDisappear()
        if pendingApply != nil { applyNow() }
    }
}
