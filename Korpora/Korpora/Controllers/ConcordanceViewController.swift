import Cocoa
import KorporaEngine
import UniformTypeIdentifiers

final class ConcordanceViewController: NSViewController {
    private enum Column: String { case disclosure, group, doc, left, kwic, right }

    private let document: ConcordanceDocument
    let queryField = CQLQueryField()
    /// "Insert pattern": starting points for dependency relations and other hard-to-type pando-CQL.
    private let patternsButton = NSButton()
    /// The corpus `queryField.completionProvider` was built for - see
    /// `updateCompletionProvider`.
    private var completionCorpusName = ""
    private let statusLabel = NSTextField(labelWithString: "")
    /// A dependency query drawn as a tree under the field, redrawn as it is typed (docs/trees.md, step 6); hidden for
    /// any other query and when View > Show Query Tree is off.
    let queryTreeView = QueryTreeView()
    let queryTreeBox = NSScrollView()
    private var queryTreeHeight: NSLayoutConstraint!
    private var queryTreeGap: NSLayoutConstraint!
    private static let maximumQueryTreeHeight: CGFloat = 160
    /// The structural (document/text) attribute shown in its own column, chosen directly in the window like the
    /// frequency composer's property list (docs/concordance-nodes.md). Hidden for a corpus without such attributes.
    private let metadataLabel = NSTextField(labelWithString: "Metadata")
    private let metadataPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    private var metadataCorpusName = ""
    /// The tokens of the query the table shows, scanned once for each query text (`nodeNamesForColouring`).
    private var nodesQuery = ""
    private var queryNodes = QueryNodes("")
    /// Right of the status while a search runs: the classic Mac cancel
    /// gesture, which is also Query > Cancel Search.
    let cancelHintLabel = NSTextField(labelWithString: "Press \u{2318}. to cancel")
    private let tableView = SortableTableView()
    private let scrollView = NSScrollView()
    // Guards against `syncSortIndicators` (which assigns `tableView.
    // sortDescriptors` to mirror the document's actual current sort) being
    // mistaken for a user header click and re-applied as a new operation.
    private var isSyncingSortIndicators = false
    // The Operations popover, while open, needs to be kept in sync with
    // `refresh()` - see its use in `refresh()` for why.
    private weak var activeOperationsPopover: OperationsPopoverController?
    // Collocation/frequency results windows are plain NSWindowControllers,
    // not NSDocuments (see docs/project-plan.md's Phase 3 writeup) - nothing
    // else keeps them alive while shown, so this array does. Entries remove
    // themselves on close (see `show(_:)` below).
    private var auxiliaryWindowControllers: [NSWindowController] = []
    /// What each analysis window shows, to save with the concordance (see `AnalysisState`).
    private var auxiliaryStates: [ObjectIdentifier: AnalysisState] = [:]

    // Inline "Extended Context" (`AppSettings.extendedContextDisplayMode
    // == .inline`) - transient UI state, not part of `ConcordanceDocument`,
    // since it's purely presentational and doesn't survive a real replay
    // (see `refresh(animated:)`).
    //
    // A set/dictionary rather than 6.6's single `expandedRowID: Int?`,
    // because `AppSettings.allowMultipleExtendedContexts` (6.6a) lets any
    // number of rows be expanded at once. With that setting off these still
    // never hold more than one entry - `collapseAllExpansions` runs first -
    // so the one-at-a-time default is preserved exactly.
    private var expandedRowIDs: Set<Int> = []
    private var expandedContexts: [Int: ConcordanceDocument.ExtendedContextText] = [:]
    /// Rows expanded to show their sentence's dependency arcs instead (`AppSettings.lineExpansion`, docs/trees.md):
    /// an expanded row is in exactly one of `expandedContexts` and this. Its line stays as it is, the arcs go below.
    private var expandedTrees: [Int: [SentenceTree]] = [:]
    /// The setting the open expansions were made under: when it changes they are closed.
    private var expansionMode = AppSettings.shared.lineExpansion

    /// Governs both presentations - see `AppSettings
    /// .allowMultipleExtendedContexts`. Read fresh rather than cached, so
    /// flipping it in Settings takes effect on the next interaction
    /// without needing a `settingsDidChange` hook.
    private var allowsMultipleExtendedContexts: Bool {
        AppSettings.shared.allowMultipleExtendedContexts
    }

    /// Whether expanding a line shows its dependency arcs: the setting asks for them and the corpus has trees.
    private var expansionShowsArcs: Bool {
        AppSettings.shared.lineExpansion == .dependencyArcs && document.hasDependencies
    }

    weak var windowController: ConcordanceWindowController?

    /// The window controller sets the KWIC | Sentence control and the Context button from this when it builds
    /// the toolbar items, before any `refresh()` has run.
    var viewMode: ConcordanceViewMode { document.viewMode }

    /// `ConcordanceWindowController` needs this to set the "KWIC | Sentence"
    /// segmented control's initial selection and the Context button's
    /// initial enabled state, both at toolbar-item-creation time, before
    /// any `refresh()`/`updateToolbarState` call happens - `document`
    /// itself stays `private` since nothing else needs broader access.

    init(document: ConcordanceDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 820, height: 520))

        queryField.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail
        // A long status (an error from the engine can be hundreds of characters) is cut short, not a reason to widen
        // the window: below the window's own size priority, so the label gives way first. The whole text is its
        // tooltip (`showStatus`).
        statusLabel.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)

        root.addSubview(queryField)
        patternsButton.translatesAutoresizingMaskIntoConstraints = false
        patternsButton.image = NSImage(
            systemSymbolName: "chevron.left.forwardslash.chevron.right", accessibilityDescription: "Insert pattern")
        patternsButton.bezelStyle = .texturedRounded
        patternsButton.toolTip = "Insert a query pattern, e.g. a dependency relation"
        patternsButton.target = self
        patternsButton.action = #selector(patternsTapped(_:))
        root.addSubview(patternsButton)
        cancelHintLabel.translatesAutoresizingMaskIntoConstraints = false
        cancelHintLabel.font = .systemFont(ofSize: 11)
        cancelHintLabel.textColor = .secondaryLabelColor
        cancelHintLabel.alignment = .right
        cancelHintLabel.isHidden = true
        cancelHintLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        cancelHintLabel.setContentHuggingPriority(.required, for: .horizontal)

        metadataLabel.translatesAutoresizingMaskIntoConstraints = false
        metadataLabel.font = .systemFont(ofSize: 11)
        metadataLabel.textColor = .secondaryLabelColor
        metadataPopUp.translatesAutoresizingMaskIntoConstraints = false
        metadataPopUp.controlSize = .small
        metadataPopUp.font = .systemFont(ofSize: 11)
        metadataPopUp.target = self
        metadataPopUp.action = #selector(metadataChosen(_:))
        metadataPopUp.toolTip = "A document or text property to show as a column, and to sort by"
        metadataPopUp.setAccessibilityLabel("Metadata attribute")
        metadataLabel.isHidden = true
        metadataPopUp.isHidden = true

        queryTreeBox.documentView = queryTreeView
        queryTreeBox.hasHorizontalScroller = true
        queryTreeBox.hasVerticalScroller = true
        queryTreeBox.autohidesScrollers = true
        queryTreeBox.borderType = .bezelBorder
        queryTreeBox.drawsBackground = true
        queryTreeBox.backgroundColor = .textBackgroundColor
        queryTreeBox.translatesAutoresizingMaskIntoConstraints = false
        queryTreeBox.setAccessibilityLabel("Query tree")
        queryTreeBox.isHidden = true
        root.addSubview(queryTreeBox)
        queryTreeHeight = queryTreeBox.heightAnchor.constraint(equalToConstant: 0)
        queryTreeGap = queryTreeBox.topAnchor.constraint(equalTo: queryField.bottomAnchor, constant: 0)

        root.addSubview(statusLabel)
        root.addSubview(cancelHintLabel)
        root.addSubview(metadataLabel)
        root.addSubview(metadataPopUp)
        root.addSubview(scrollView)

        NSLayoutConstraint.activate([
            queryField.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            queryField.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            queryField.trailingAnchor.constraint(equalTo: patternsButton.leadingAnchor, constant: -6),
            patternsButton.topAnchor.constraint(equalTo: queryField.topAnchor),
            patternsButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            patternsButton.widthAnchor.constraint(equalToConstant: 34),

            queryTreeGap,
            queryTreeHeight,
            queryTreeBox.leadingAnchor.constraint(equalTo: queryField.leadingAnchor),
            queryTreeBox.trailingAnchor.constraint(equalTo: queryField.trailingAnchor),
            statusLabel.topAnchor.constraint(equalTo: queryTreeBox.bottomAnchor, constant: 4),
            statusLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 8),
            statusLabel.trailingAnchor.constraint(equalTo: cancelHintLabel.leadingAnchor, constant: -8),
            statusLabel.heightAnchor.constraint(equalToConstant: 16),
            cancelHintLabel.trailingAnchor.constraint(equalTo: metadataLabel.leadingAnchor, constant: -8),
            cancelHintLabel.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor),
            metadataLabel.trailingAnchor.constraint(equalTo: metadataPopUp.leadingAnchor, constant: -4),
            metadataLabel.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor),
            metadataPopUp.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -8),
            metadataPopUp.centerYAnchor.constraint(equalTo: statusLabel.centerYAnchor),
            metadataPopUp.widthAnchor.constraint(lessThanOrEqualToConstant: 220),

            scrollView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 6),
            scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: root.bottomAnchor),
        ])

        view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setUpTableView()
        setUpContextMenu()

        queryField.onChange = { [weak self] in self?.updateQueryTree() }
        queryField.text = document.initialQuery
        queryField.onSubmit = { [weak self] in self?.runQuery() }
        updateCompletionProvider()
        updateMetadataMenu()

        document.viewStateProvider = { [weak self] in self?.currentViewState() ?? .init() }
        document.onRestoreViewState = { [weak self] state in self?.restoreViewState(state) }
        // The selection and the scroll position are saved with the concordance (a change is a change of the document).
        NotificationCenter.default.addObserver(forName: NSTableView.selectionDidChangeNotification, object: tableView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.document.markChanged() }
        }
        NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: scrollView, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.document.markChanged() }
        }
        document.analysisStatesProvider = { [weak self] in self?.currentAnalysisStates() ?? [] }
        document.onRestoreAnalyses = { [weak self] states in self?.restoreAnalyses(states) }
        document.onResultsChanged = { [weak self] animated in self?.refresh(animated: animated) }
        document.onRowsLoaded = { [weak self] range in self?.rowsArrived(range) }
        // The corpus's row height and language (docs/typography.md): known once its word list has been read.
        document.onTypographyChanged = { [weak self] in self?.applyTypography() }
        applyTypography()
        refresh()

        NotificationCenter.default.addObserver(
            self, selector: #selector(settingsDidChange), name: AppSettings.didChangeNotification, object: nil)
    }

    /// A font/color-setting change doesn't touch `document.rows`, so the
    /// diffable data source (keyed on row `id`, not content) wouldn't
    /// otherwise know to redraw anything - force every visible cell to
    /// rebuild. Also re-applies `usesAlternatingRowBackground`, the one
    /// setting that lives on the table view itself rather than being read
    /// fresh per-cell.
    /// The query tree for the query as it stands: shown for a dependency query while View > Show Query Tree is on, as
    /// tall as the tree up to `maximumQueryTreeHeight` (it scrolls beyond).
    func updateQueryTree() {
        let tree = QueryTree(queryField.text)
        let shown = AppSettings.shared.showsQueryTree && tree.isDependencyQuery
        if queryTreeView.tree != tree { queryTreeView.tree = tree }
        queryTreeView.setFrameSize(queryTreeView.intrinsicContentSize)
        queryTreeBox.isHidden = !shown
        // A border is 2 points even at height 0: none while hidden, so the status line sits where it always did.
        queryTreeBox.borderType = shown ? .bezelBorder : .noBorder
        queryTreeGap?.constant = shown ? 6 : 0
        queryTreeHeight?.constant = shown
            ? min(queryTreeView.intrinsicContentSize.height + 2, Self.maximumQueryTreeHeight) : 0
    }

    /// View > Show Query Tree: for every window (a setting).
    @objc func toggleQueryTree(_ sender: Any?) {
        AppSettings.shared.showsQueryTree.toggle()
    }

    @objc private func settingsDidChange() {
        updateQueryTree()
        // The fonts first: the resolver also hears this notification, but not necessarily before this window does.
        ScriptFontResolver.shared.reset()
        document.refreshTypography()
        tableView.usesAlternatingRowBackgroundColors = AppSettings.shared.usesAlternatingRowBackground
        // `allowMultipleExtendedContexts` (6.6a) can be toggled while this
        // window is open: show/hide the triangle column to match, and if
        // it was just switched *off* while several rows were expanded,
        // collapse them rather than leaving a state the setting no longer
        // permits (and which nothing would then bring back into line).
        updateDisclosureColumn()
        if !allowsMultipleExtendedContexts, expandedRowIDs.count > 1 {
            collapseAllExpansions()
        }
        if AppSettings.shared.lineExpansion != expansionMode {
            expansionMode = AppSettings.shared.lineExpansion
            collapseAllExpansions()
        }
        tableView.reloadData()
    }

    private func runQuery() {
        document.runQuery(queryField.text)
    }

    /// The language of a stretch of text from this corpus: its own when the corpus mixes several, else the corpus's.
    private func contextLanguage(_ text: String) -> String? {
        document.typography.perLineLanguage ? LineLanguage.detect(in: text) : document.typography.language
    }

    /// The table's row height and the cells' language follow the corpus (a fixed height, so that a result of millions
    /// of hits needs no height per row).
    private func applyTypography() {
        let height = CGFloat(document.typography.rowHeight)
        guard tableView.rowHeight != height else { tableView.reloadData(); return }
        tableView.rowHeight = height
        tableView.reloadData()
    }

    // MARK: - Toolbar actions

    /// What a popover hangs from: the button that was clicked, or, when the action came from a menu
    /// command, the toolbar item's place in the window.
    private func popoverAnchor(_ sender: Any?, for item: NSToolbarItem.Identifier) -> NSView {
        (sender as? NSView) ?? windowController?.anchorView(for: item) ?? view
    }

    @objc func patternsTapped(_ sender: NSButton) {
        let available = queryField.completionProvider.map { Set($0.attributeNames) }
        let menu = CQLPatterns.makeMenu(target: self, action: #selector(insertPattern(_:)), availableAttributes: available)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func insertPattern(_ item: NSMenuItem) {
        guard let template = item.representedObject as? String else { return }
        queryField.insertPattern(template)
    }

    @objc func sortTapped(_ sender: Any?) {
        let popover = NSPopover()
        let controller = SortPopoverController()
        controller.attributes = document.attributeNames
        controller.textAttribute = document.textAttribute
        controller.shownAttribute = document.kwicAttr
        controller.onApply = { [weak self, weak popover] criteria in
            self?.document.performSort(criteria)
            popover?.close()
        }
        popover.contentViewController = controller
        popover.behavior = .transient
        let anchor = popoverAnchor(sender, for: ConcordanceWindowController.ItemID.sort)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    @objc func shuffleTapped(_ sender: Any) {
        document.performShuffle()
    }

    @objc func sampleTapped(_ sender: Any?) {
        let popover = NSPopover()
        let controller = SamplePopoverController()
        controller.onApply = { [weak self, weak popover] lines in
            self?.document.performSample(lines: lines)
            popover?.close()
        }
        popover.contentViewController = controller
        popover.behavior = .transient
        let anchor = popoverAnchor(sender, for: ConcordanceWindowController.ItemID.sample)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    @objc func viewModeChanged(_ sender: NSSegmentedControl) {
        document.setViewMode(sender.selectedSegment == 1 ? .sentence : .kwic)
    }

    @objc func attributesTapped(_ sender: Any?) {
        let popover = NSPopover()
        let controller = AttributeDisplayPopoverController()
        controller.corpusName = document.corpusName
        controller.primaryAttribute = document.kwicAttr
        controller.display = document.attributeDisplay
        // A token of the query can have attributes of its own when there are two or more of them.
        let nodes = QueryNodes(document.initialQuery)
        if nodes.unsupportedReason == nil, nodes.nodes.count >= 2, nodes.nodes.allSatisfy(\.isPickable) {
            controller.nodes = nodes.nodes.map { (index: $0.index, name: $0.name) }
        }
        controller.selectedStructuralAttribute = document.structuralAttributeToShow
        // Applied as it is changed, no Apply button: only what changed is passed on (each is a re-read of the lines).
        controller.onChange = { [weak self] display, structuralAttribute in
            guard let self else { return }
            if display != document.attributeDisplay { document.setAttributeDisplay(display) }
            if structuralAttribute != document.structuralAttributeToShow {
                document.setStructuralAttributeDisplay(structuralAttribute)
                updateStructuralColumn()
            }
        }
        popover.contentViewController = controller
        popover.behavior = .transient
        let anchor = popoverAnchor(sender, for: ConcordanceWindowController.ItemID.attributes)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    /// The structural-attribute column is hidden entirely (rather than
    /// always shown but empty) whenever no structural attribute is
    /// configured, and titled after whichever one is - e.g. "doc.title",
    /// not a fixed "Doc" - so multiple lines' worth of context isn't
    /// needed to tell what the column even shows. The initial state
    /// (including for a reopened saved document already carrying a
    /// non-nil `structuralAttributeToShow`) is set directly in
    /// `setUpTableView`; this is the update path for `attributesTapped`'s
    /// Apply changing it afterward.
    private func updateStructuralColumn() {
        guard let column = tableView.tableColumn(withIdentifier: .init(Column.doc.rawValue)) else { return }
        column.isHidden = document.structuralAttributeToShow == nil
        column.title = document.structuralAttributeToShow ?? "Doc"
        syncMetadataPopUp()
        syncSortIndicators()
    }

    /// Fills the Metadata pop-up from the corpus's structural attributes (once for each corpus: a document made with
    /// Cmd-N has none until its corpus is chosen, as with `updateCompletionProvider`).
    private func updateMetadataMenu() {
        let corpusName = document.corpusName
        guard corpusName != metadataCorpusName else { return }
        metadataCorpusName = corpusName
        metadataPopUp.removeAllItems()
        metadataLabel.isHidden = true
        metadataPopUp.isHidden = true
        guard !corpusName.isEmpty else { return }
        Task { @MainActor [weak self] in
            guard let self, let corpus = try? await Engines.default.openCorpus(name: corpusName),
                  let info = try? await corpus.info(), metadataCorpusName == corpusName else { return }
            let names = info.structures.flatMap { structure in structure.attributes.map { "\(structure.name).\($0)" } }
            guard !names.isEmpty else { return }
            metadataPopUp.removeAllItems()
            metadataPopUp.addItem(withTitle: "None")
            metadataPopUp.menu?.addItem(.separator())
            for name in names { metadataPopUp.addItem(withTitle: name) }
            metadataLabel.isHidden = false
            metadataPopUp.isHidden = false
            syncMetadataPopUp()
        }
    }

    /// Makes the pop-up show what the document shows (it can also be set from the Attributes popover).
    private func syncMetadataPopUp() {
        guard !metadataPopUp.isHidden else { return }
        if let attribute = document.structuralAttributeToShow {
            if metadataPopUp.indexOfItem(withTitle: attribute) >= 0 {
                metadataPopUp.selectItem(withTitle: attribute)
            } else {
                // Saved with the document but not in the corpus's list (renamed, or the list is not loaded).
                metadataPopUp.addItem(withTitle: attribute)
                metadataPopUp.selectItem(withTitle: attribute)
            }
        } else {
            metadataPopUp.selectItem(at: 0)
        }
    }

    @objc private func metadataChosen(_ sender: NSPopUpButton) {
        let attribute = sender.indexOfSelectedItem == 0 ? nil : sender.titleOfSelectedItem
        guard attribute != document.structuralAttributeToShow else { return }
        document.setStructuralAttributeDisplay(attribute)
        updateStructuralColumn()
    }

    @objc func historyTapped(_ sender: Any?) {
        let popover = NSPopover()
        let controller = HistoryPopoverController()
        controller.entries = QueryHistoryStore.recentEntries()
        controller.onSelect = { [weak self, weak popover] entry in
            guard let self else { return }
            queryField.text = entry.query
            document.corpusName = entry.corpusName
            document.subcorpus = entry.subcorpusName.flatMap { name in
                SubcorpusLibrary.subcorpora(of: entry.corpusName).first { $0.name == name }
            }
            document.runQuery(entry.query)
            popover?.close()
        }
        controller.onClear = { [weak controller] in
            QueryHistoryStore.clear()
            controller?.entries = []
        }
        popover.contentViewController = controller
        popover.behavior = .transient
        let anchor = popoverAnchor(sender, for: ConcordanceWindowController.ItemID.history)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    @objc func contextTapped(_ sender: Any?) {
        let popover = NSPopover()
        let currentLeft = Int(document.leftContext.replacingOccurrences(of: "-", with: "")) ?? 10
        let currentRight = Int(document.rightContext) ?? 10
        let controller = ContextPopoverController(left: currentLeft, right: currentRight)
        controller.onApply = { [weak self, weak popover] left, right in
            self?.document.setContext(left: left, right: right)
            popover?.close()
        }
        popover.contentViewController = controller
        popover.behavior = .transient
        let anchor = popoverAnchor(sender, for: ConcordanceWindowController.ItemID.context)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    @objc func operationsTapped(_ sender: Any?) {
        let popover = NSPopover()
        let controller = OperationsPopoverController()
        updateOperationsPopover(controller)
        activeOperationsPopover = controller
        controller.onRemove = { [weak self, weak controller] index in
            guard let self, let controller else { return }
            document.removeOperation(at: index)
            updateOperationsPopover(controller)
        }
        controller.onClearLineGroup = { [weak self, weak controller] group in
            guard let self, let controller else { return }
            document.performClearLineGroup(group)
            updateOperationsPopover(controller)
        }
        popover.contentViewController = controller
        popover.behavior = .transient
        let anchor = popoverAnchor(sender, for: ConcordanceWindowController.ItemID.operations)
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    private func updateOperationsPopover(_ controller: OperationsPopoverController) {
        controller.operations = document.operations.enumerated()
            .filter { !$0.element.isLineGroupOperation }
            .map { (index: $0.offset, summary: $0.element.summary) }
        // Sourced from the concordance's current per-row group, not raw
        // operation counts, so a line reassigned between groups is only
        // ever counted under its actual current group.
        Task { @MainActor in
            let counts = await document.lineGroupCounts()
            controller.lineGroups = counts.keys.sorted().map { (group: $0, lineCount: counts[$0]!) }
        }
    }

    @objc func collocationsTapped(_ sender: Any) {
        let composer = CollocationComposerController()
        composer.infoProvider = { [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.document.engine.openCorpus(name: self.document.corpusName).info()
        }
        composer.query = document.initialQuery
        composer.hitCount = document.rowCount
        composer.hitProvider = { [weak self] row, attributes in
            guard let self else { throw CancellationError() }
            return try await self.document.hitNodes(at: row, attributes: attributes)
        }
        composer.onRun = { [weak self] spec in
            guard let self else { return }
            Task { @MainActor in
                do {
                    let items = try await self.document.collocations(spec)
                    self.show(CollocationWindowController(spec: spec, items: items, source: self.document.analysisSource()),
                              state: .collocation(spec))
                } catch {
                    self.showErrorAlert(error)
                }
            }
        }
        presentAsSheet(composer)
    }

    @objc func frequenciesTapped(_ sender: Any) {
        let composer = FrequencyComposerController()
        composer.infoProvider = { [weak self] in
            guard let self else { throw CancellationError() }
            return try await self.document.engine.openCorpus(name: self.document.corpusName).info()
        }
        composer.query = document.initialQuery
        composer.hitCount = document.rowCount
        composer.hitProvider = { [weak self] row, attributes in
            guard let self else { throw CancellationError() }
            return try await self.document.hitNodes(at: row, attributes: attributes)
        }
        composer.onRun = { [weak self] fields, sortKeys, minFrequency, nodes in
            guard let self else { return }
            Task { @MainActor in
                do {
                    let table = try await self.document.frequencyTable(fields, minFrequency: minFrequency)
                    self.show(FrequencyWindowController(table: table, sortKeys: sortKeys, minFrequency: minFrequency, nodes: nodes,
                                                        source: self.document.analysisSource()),
                              state: .frequency(fields: fields, sortKeys: sortKeys, minFrequency: minFrequency))
                } catch {
                    self.showErrorAlert(error)
                }
            }
        }
        presentAsSheet(composer)
    }

    /// Where the current view's hits fall across the corpus.
    @objc func dispersionTapped(_ sender: Any) {
        Task { @MainActor in
            do {
                let distribution = try await document.hitDistribution()
                show(DispersionWindowController(query: document.initialQuery, distribution: distribution, source: document.analysisSource()),
                     state: .dispersion)
            } catch {
                showErrorAlert(error)
            }
        }
    }

    /// File > Export… (`ResultsExporting`, see `AppDelegate.makeMainMenu`): every row of the view as CSV, tab-separated
    /// text or a workbook (at most a sheet's worth of lines: the panel asks first). The inline attributes are included
    /// at first when the table shows some.
    @objc func exportResults(_ sender: Any?) {
        guard let window = view.window else { return }
        ExportPanel.run(in: window, suggestedName: document.corpusName.isEmpty ? "Concordance" : document.corpusName,
                        formats: ExportFormatOption.concordance, formatDefaultsKey: "ExportConcordanceFormat",
                        inlineAttributes: document.attributeDisplay.hasInline, lineCount: document.rowCount) { [weak self] choice in
            guard let self else { return }
            let source = [AnalysisSource.Line(label: "Concordance", value: self.document.displayName)] + self.document.sourceLines
            self.export(choice, display: choice.includeInlineAttributes ? self.document.attributeDisplay : nil,
                        source: source, title: window.title)
        }
    }

    /// Writes the rows of the view (all, or `choice.lineLimit`), a chunk at a time (a result can have millions of rows,
    /// which are never all in memory), to a temporary file that then replaces the chosen one; the status line counts
    /// along. `source` goes into the file's metadata, and into the file when the user chose so: rows above a CSV or
    /// tab-separated table, a "Source" sheet in a workbook (which also has it as its Comments, with `title`).
    @discardableResult
    func export(_ choice: ExportPanel.Choice, display: AttributeDisplay?, source: [AnalysisSource.Line],
                title: String) -> Task<Void, Never> {
        let nodeCount = nodeNamesForColouring().count
        let colours = ConcordanceExporter.Colours(
            match: PassageExporter.hex(AppSettings.shared.matchColor),
            attribute: PassageExporter.hex(AppSettings.shared.positionalAttributeColor),
            nodes: nodeCount == 0 ? nil : (0..<nodeCount).map { PassageExporter.hex(NodeColors.color(at: $0)) })
        let url = choice.url
        let count = min(document.rowCount, choice.lineLimit ?? document.rowCount)
        let partial = FileManager.default.temporaryDirectory
            .appendingPathComponent("Korpora export \(UUID().uuidString)")
        return Task { @MainActor in
            defer { try? FileManager.default.removeItem(at: partial) }
            do {
                var written = 0
                @MainActor func progress(_ rows: Int) {
                    written += rows
                    statusLabel.stringValue = "Exporting \(written.formatted()) of \(count.formatted()) lines…"
                }
                if choice.format == .xlsx {
                    let sheet = try XLSXWriter.SheetStream(name: "Concordance", widths: ConcordanceExporter.workbookWidths,
                                                           alignments: ConcordanceExporter.workbookAlignments)
                    try sheet.append([ConcordanceExporter.headerCells])
                    try await document.forEachRow(limit: count) { rows in
                        try sheet.append(ConcordanceExporter.styledCells(for: rows, display: display, colours: colours))
                        progress(rows.count)
                    }
                    try XLSXWriter.write(sheet, then: choice.includeSource ? [TableExporter.sourceSheet(source)] : [],
                                         properties: .init(title: title, description: source.map(\.text).joined(separator: "\n")),
                                         to: partial)
                } else {
                    let format = ConcordanceExportFormat(choice.format)
                    FileManager.default.createFile(atPath: partial.path, contents: nil)
                    let handle = try FileHandle(forWritingTo: partial)
                    defer { try? handle.close() }
                    let preamble = choice.includeSource ? TableExporter.sourceRows(source, format: format) : ""
                    try handle.write(contentsOf: Data((preamble + ConcordanceExporter.header(format: format)).utf8))
                    try await document.forEachRow(limit: count) { rows in
                        let text = ConcordanceExporter.lines(for: rows, format: format, display: display)
                        try handle.write(contentsOf: Data(text.utf8))
                        progress(rows.count)
                    }
                    try handle.close()
                }
                if FileManager.default.fileExists(atPath: url.path) {
                    _ = try FileManager.default.replaceItemAt(url, withItemAt: partial)
                } else {
                    try FileManager.default.moveItem(at: partial, to: url)
                }
                ExportMetadata.write(source, to: url)
                showStatus(document.status)
            } catch {
                showStatus(document.status)
                showErrorAlert(error)
            }
        }
    }

    /// File-menu action (see `AppDelegate.makeMainMenu`) - hands the table
    /// straight to the standard macOS print panel rather than building a
    /// bespoke PDF export: the print panel already offers "Save as PDF",
    /// so this covers both without a second code path.
    @objc func printWindowContents(_ sender: Any?) {
        guard let window = view.window else { return }
        // The corpus, then the query as it looks on screen, then the hit
        // count; the print panel has a checkbox to leave them out (see
        // `WindowPrinting`, which also makes room for them at the page top).
        let header = PrintHeader.attributed(["Concordance \u{2013} \(document.corpusLabel)"]) + [
            CQLQueryField.syntaxColoredAttributedString(
                for: document.initialQuery, font: .monospacedSystemFont(ofSize: 12, weight: .regular)),
            NSAttributedString(string: document.status, attributes: [
                .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.darkGray,
            ]),
        ]
        WindowPrinting.run(tableView, jobTitle: window.title, header: header, in: window)
    }

    /// Shows a disposable auxiliary results window and keeps it alive (see
    /// `auxiliaryWindowControllers`) until it's closed.
    private func show(_ windowController: NSWindowController, state: AnalysisState? = nil, frame: NSRect? = nil) {
        auxiliaryWindowControllers.append(windowController)
        // The system's window restoration is for the concordance; its analysis windows are opened again by the
        // concordance (`restoreAnalyses`). Left restorable, AppKit's saved-state writer hung a quit that had them open.
        windowController.window?.isRestorable = false
        if let state { auxiliaryStates[ObjectIdentifier(windowController)] = state }
        if let frame { windowController.window?.setFrame(frame, display: false) }
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: windowController.window, queue: .main
        ) { [weak self, weak windowController] _ in
            guard let self, let windowController else { return }
            auxiliaryWindowControllers.removeAll { $0 === windowController }
            auxiliaryStates[ObjectIdentifier(windowController)] = nil
            // Closed by the user: it is not to come back. (At a quit the windows are not closed one by one.)
            document.analysesChanged()
        }
        windowController.showWindow(nil)
        windowController.window?.makeKeyAndOrderFront(nil)
        if state != nil { document.analysesChanged() }
    }

    /// The selected row and the one at the top of the table.
    func currentViewState() -> ConcordanceDocument.ViewState {
        let visible = tableView.rows(in: tableView.visibleRect)
        return .init(selectedRow: tableView.selectedRow >= 0 ? tableView.selectedRow : nil,
                     topRow: visible.length > 0 && visible.location > 0 ? visible.location : nil)
    }

    /// Puts the selection and the scroll position back, once the rows are in the table.
    func restoreViewState(_ state: ConcordanceDocument.ViewState) {
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            guard let self else { return }
            let rows = tableView.numberOfRows
            if let row = state.selectedRow, row < rows { tableView.selectRowIndexes([row], byExtendingSelection: false) }
            if let top = state.topRow, top < rows {
                tableView.scroll(NSPoint(x: 0, y: tableView.rect(ofRow: top).minY))
            }
            #if DEBUG
            ScreenshotHook.concordanceRestored(self, document: document)
            #endif
        }
    }

    /// The analysis windows open now, with where they are.
    func currentAnalysisStates() -> [AnalysisState] {
        auxiliaryWindowControllers.compactMap { controller in
            guard var state = auxiliaryStates[ObjectIdentifier(controller)] else { return nil }
            state.frame = controller.window.map { NSStringFromRect($0.frame) }
            return state
        }
    }

    /// Opens again the analysis windows the concordance had (its results are in): each is made again from what was
    /// asked, so it shows the current corpus, and goes back where it was. One that can't be made (a corpus that has
    /// changed) is left out.
    func restoreAnalyses(_ states: [AnalysisState]) {
        Task { @MainActor in
            for state in states {
                do {
                    switch state.kind {
                    case .frequency:
                        guard let fields = state.fields, !fields.isEmpty else { continue }
                        let minimum = state.minFrequency ?? 1
                        let sortKeys = state.sortKeys ?? []
                        let table = try await document.frequencyTable(fields, minFrequency: minimum)
                        show(FrequencyWindowController(table: table, sortKeys: sortKeys, minFrequency: minimum,
                                                       nodes: QueryNodes(document.initialQuery),
                                                       source: document.analysisSource()),
                             state: state, frame: state.visibleFrame)
                    case .collocation:
                        guard let spec = state.collocation else { continue }
                        let items = try await document.collocations(spec)
                        show(CollocationWindowController(spec: spec, items: items, source: document.analysisSource()),
                             state: state, frame: state.visibleFrame)
                    case .dispersion:
                        let distribution = try await document.hitDistribution()
                        show(DispersionWindowController(query: document.initialQuery, distribution: distribution,
                                                        source: document.analysisSource()),
                             state: state, frame: state.visibleFrame)
                    }
                } catch {
                    continue
                }
            }
        }
    }

    private func showErrorAlert(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Couldn’t run the request"
        alert.informativeText = "\(error)"
        if let window = windowController?.window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }

    // MARK: - Table view

    private func setUpTableView() {
        tableView.usesAlternatingRowBackgroundColors = AppSettings.shared.usesAlternatingRowBackground
        tableView.style = .plain
        tableView.headerView = NSTableHeaderView()
        // NSTableView.allowsMultipleSelection defaults to false - only
        // matters for a programmatically-created table like this one, since
        // Interface Builder's default checkbox state is checked.
        tableView.allowsMultipleSelection = true

        // Per-row expand/collapse triangle for inline Extended Context
        // (6.6a). Only shown when several rows may be expanded at once -
        // see `updateDisclosureColumn` for why, and note the overlay's
        // leading inset deliberately clears this column so the triangle
        // stays clickable while its own row is expanded.
        let disclosure = NSTableColumn(identifier: .init(Column.disclosure.rawValue))
        disclosure.title = ""
        disclosure.width = 18
        disclosure.minWidth = 18
        disclosure.maxWidth = 18
        disclosure.resizingMask = []
        disclosure.isHidden = !allowsMultipleExtendedContexts && !expansionShowsArcs

        let group = NSTableColumn(identifier: .init(Column.group.rawValue))
        group.title = ""
        group.width = 32
        group.minWidth = 32
        group.maxWidth = 32
        group.resizingMask = []
        group.isHidden = !document.hasLineGroups

        // Fixed-width (manual drag only, no auto-grow) like `group` - a
        // structural attribute value (e.g. "doc.title") is constant for
        // the whole line, so it doesn't participate in the Left/Right
        // symmetric-growth centering below. Hidden (zero width) and
        // titled after the chosen attribute unless
        // `document.structuralAttributeToShow` is set - see
        // `updateStructuralColumn`.
        let doc = NSTableColumn(identifier: .init(Column.doc.rawValue))
        doc.title = document.structuralAttributeToShow ?? "Doc"
        doc.resizingMask = .userResizingMask
        doc.width = 120
        doc.minWidth = 0
        doc.isHidden = document.structuralAttributeToShow == nil
        doc.sortDescriptorPrototype = NSSortDescriptor(key: Column.doc.rawValue, ascending: true)

        // Left/Right both auto-resize (and start at equal widths) while
        // Match only resizes by manual drag - combined with
        // `.uniformColumnAutoresizingStyle` below, this keeps Left and
        // Right growing together as the window widens, so Match (the
        // actual keyword) stays visually centered instead of drifting
        // left the way `.lastColumnOnlyAutoresizingStyle` (widening only
        // the last column) used to make it.
        let left = NSTableColumn(identifier: .init(Column.left.rawValue))
        left.title = "Left"
        left.resizingMask = [.userResizingMask, .autoresizingMask]
        left.width = 270
        left.sortDescriptorPrototype = NSSortDescriptor(key: Column.left.rawValue, ascending: true)

        let kwic = NSTableColumn(identifier: .init(Column.kwic.rawValue))
        kwic.title = "Match"
        kwic.resizingMask = .userResizingMask
        kwic.width = 160
        kwic.sortDescriptorPrototype = NSSortDescriptor(key: Column.kwic.rawValue, ascending: true)

        let right = NSTableColumn(identifier: .init(Column.right.rawValue))
        right.title = "Right"
        right.resizingMask = [.userResizingMask, .autoresizingMask]
        right.width = 270
        right.sortDescriptorPrototype = NSSortDescriptor(key: Column.right.rawValue, ascending: true)

        tableView.addTableColumn(disclosure)
        tableView.addTableColumn(group)
        tableView.addTableColumn(doc)
        tableView.addTableColumn(left)
        tableView.addTableColumn(kwic)
        tableView.addTableColumn(right)
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.onSortDescriptorsChange = { [weak self] in self?.headerSortChanged($0) }

        tableView.dataSource = self
        tableView.delegate = self
        // Double-click a line to show its Extended Context (6.6a) - the
        // same action the "Extended Context…" context-menu item runs, and
        // like it, keyed off `clickedRow`. AppKit reports `clickedRow ==
        // -1` for a double-click that didn't land on a row (the header,
        // or empty space below the last line), which `showExtendedContext`
        // already rejects via its `rows.indices.contains` guard - so a
        // double-click on a sort header can't be mistaken for a row.
        tableView.target = self
        tableView.doubleAction = #selector(showExtendedContext(_:))

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true

        // Left/Right auto-grow with the window (see the comment above on
        // `left`/`right`), so the currently-expanded row's word-wrapped
        // height (sized to those columns' widths - see
        // `tableView(_:heightOfRow:)`) needs recomputing after a resize,
        // not just after the row is first expanded.
        NotificationCenter.default.addObserver(
            self, selector: #selector(columnDidResize), name: NSTableView.columnDidResizeNotification, object: tableView)
    }

    /// Left/Right auto-grow changes the table's width, so every expanded
    /// row's word-wrapped height needs recomputing - all of them now, not
    /// just one (6.6a). Dragging the structural-attribute column also
    /// moves the overlay's leading inset, so the on-screen overlays get
    /// re-laid-out here too.
    @objc private func columnDidResize(_ notification: Notification) {
        guard !expandedRowIDs.isEmpty else { return }
        tableView.noteHeightOfRows(withIndexesChanged: IndexSet(expandedRowIDs))
        for row in expandedRowIDs {
            guard let rowView = tableView.rowView(atRow: row, makeIfNecessary: false) else { continue }
            applyOverlay(to: rowView, row: row)
        }
    }

    /// Shows/hides the 6.6a disclosure-triangle column to match
    /// `AppSettings.allowMultipleExtendedContexts`, which can be toggled
    /// while a concordance window is already open (see
    /// `settingsDidChange`).
    private func updateDisclosureColumn() {
        guard let column = tableView.tableColumns.first(
            where: { $0.identifier.rawValue == Column.disclosure.rawValue }) else { return }
        // With arcs, the triangle is the way to open them (double-click is the extended context's).
        column.isHidden = !allowsMultipleExtendedContexts && !expansionShowsArcs
    }

    /// The line-group column is an empty strip until a line is put in a group, so it is shown only while the
    /// concordance has line groups (`refresh()` calls this after every change to them).
    private func updateGroupColumn() {
        guard let column = tableView.tableColumn(withIdentifier: .init(Column.group.rawValue)) else { return }
        column.isHidden = !document.hasLineGroups
    }

    /// Header click (or programmatic assignment from `syncSortIndicators`)
    /// changed `tableView.sortDescriptors`. AppKit already computed the
    /// correct ascending/descending toggle for a re-click on the same
    /// column before calling this - see `SortableTableView`.
    private func headerSortChanged(_ descriptors: [NSSortDescriptor]) {
        guard !isSyncingSortIndicators,
              let descriptor = descriptors.first,
              let key = descriptor.key,
              let column = Column(rawValue: key) else { return }
        let level: SortLevel
        switch column {
        case .left: level = SortLevel(attribute: document.textAttribute, anchor: .left, span: 1)
        // The words around a hit can only be sorted by their spelling; the hit itself by what is shown.
        case .kwic: level = SortLevel(attribute: document.kwicAttr, anchor: .kwic, span: 1)
        case .right: level = SortLevel(attribute: document.textAttribute, anchor: .right, span: 1)
        case .doc:
            // The structural attribute column (doc.title, text.treebank, ...) sorts by its value.
            guard let attribute = document.structuralAttributeToShow else { return }
            level = SortLevel(attribute: attribute, anchor: .region, span: 1)
        case .disclosure, .group: return
        }
        document.performSort(SortCriteria(level), descending: !descriptor.ascending)
    }

    /// Mirrors the document's actual current sort (however it was set - a
    /// header click, the toolbar's Sort popover, or after undo/redo) onto
    /// the column headers' indicator triangles. A sort that isn't a
    /// single-level sort on the shown text of one of these columns clears every
    /// indicator, since it doesn't correspond to any header.
    private func syncSortIndicators() {
        isSyncingSortIndicators = true
        defer { isSyncingSortIndicators = false }

        var matchedColumn: Column?
        var matchedAscending = true
        if let (level, descending) = document.operations.last(where: { $0.singleLevelSort != nil })?.singleLevelSort {
            switch level.anchor {
            case .left where level.attribute == document.textAttribute: matchedColumn = .left
            case .kwic where level.attribute == document.kwicAttr: matchedColumn = .kwic
            case .right where level.attribute == document.textAttribute: matchedColumn = .right
            case .region where level.attribute == document.structuralAttributeToShow: matchedColumn = .doc
            default: break
            }
            matchedAscending = !descending
        }

        for column in tableView.tableColumns {
            guard let identifier = Column(rawValue: column.identifier.rawValue),
                  identifier != .group else { continue }
            if identifier == matchedColumn {
                tableView.setIndicatorImage(
                    NSImage(named: matchedAscending ? "NSAscendingSortIndicator" : "NSDescendingSortIndicator"),
                    in: column)
            } else {
                tableView.setIndicatorImage(nil, in: column)
            }
        }
        tableView.sortDescriptors = matchedColumn.map {
            [NSSortDescriptor(key: $0.rawValue, ascending: matchedAscending)]
        } ?? []
    }

    private func makeCell(for column: NSTableColumn?, rowID: Int) -> NSView {
        guard rowID >= 0, rowID < document.rowCount else { return NSView() }
        let kind = column.flatMap { Column(rawValue: $0.identifier.rawValue) }
        // An expanded row's *text* is rendered entirely by the overlay
        // `applyOverlay` adds to its `NSTableRowView` (one continuous
        // paragraph, not chopped by column boundaries), so the Left/Match/
        // Right cells underneath go blank. The leading metadata columns
        // are the exception (6.6a item 2): the overlay now starts to their
        // right rather than covering them, so they keep their content -
        // that's the whole point, since a covered disclosure triangle
        // couldn't be clicked to collapse the row again.
        if expandedContexts[rowID] != nil, let kind, !Self.leadingMetadataColumns.contains(kind) {
            return NSView()
        }
        if kind == .disclosure {
            return makeDisclosureCell(rowID: rowID)
        }
        // A row with its arcs open keeps its line at the top, one row high; the arcs are below (`applyOverlay`).
        if expandedTrees[rowID] != nil {
            let cell = makeLineCell(for: column, rowID: rowID, kind: kind)
            let container = NSView()
            cell.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(cell)
            NSLayoutConstraint.activate([
                cell.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                cell.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                cell.topAnchor.constraint(equalTo: container.topAnchor),
                cell.heightAnchor.constraint(equalToConstant: tableView.rowHeight),
            ])
            return container
        }
        return makeLineCell(for: column, rowID: rowID, kind: kind)
    }

    /// The cell of a line's column as the table shows it.
    private func makeLineCell(for column: NSTableColumn?, rowID: Int, kind: Column?) -> NSView {
        // Not read from the engine yet (it is being fetched: `rowsArrived` redraws it).
        guard let row = document.row(at: rowID) else { return NSView() }
        let cell = KWICCellView()
        let display = document.attributeDisplay
        let nodeNames = nodeNamesForColouring()
        func configure(_ tokens: [KWICToken], alignment: NSTextAlignment, style: KWICCellView.Style) {
            let colour = style == .highlighted && !nodeNames.isEmpty
            // The match has the attributes of its nodes; the words around it those of the context (or the match's).
            let placement = style == .highlighted ? display.match : display.effectiveContext
            let displayLine = KWICFormatter.displayLine(
                for: tokens, inlineAttributes: placement.inline, tooltipAttributes: placement.tooltip,
                nodeNames: colour ? nodeNames : [], nodePlacements: style == .highlighted ? display.nodes : [:])
            cell.configure(displayLine: displayLine, alignment: alignment, style: style,
                           language: row.language ?? document.typography.language, colourNodes: colour)
        }
        switch kind {
        case .group:
            cell.configureGroup(row.group)
        case .doc:
            cell.configureStructuralInfo(row.structuralAttributeValue ?? "")
        case .left:
            configure(row.line.leftTokens, alignment: .right, style: .plain)
        case .kwic:
            configure(row.line.kwicTokens, alignment: .center, style: .highlighted)
        case .right:
            configure(row.line.rightTokens, alignment: .left, style: .plain)
        case .disclosure, nil:
            break
        }
        return cell
    }

    /// The names of the query's tokens when the match is to be drawn in their colours: the setting is on and the query
    /// has two or more (a single token's colour says nothing, and the match colour is the user's choice); else empty.
    private func nodeNamesForColouring() -> [String] {
        guard AppSettings.shared.coloursQueryNodes else { return [] }
        let query = document.initialQuery
        if query != nodesQuery { nodesQuery = query; queryNodes = QueryNodes(query) }
        guard queryNodes.unsupportedReason == nil, queryNodes.nodes.count >= 2 else { return [] }
        return queryNodes.nodes.map(\.name)
    }

    /// The columns that sit *left* of the KWIC text and hold per-line
    /// metadata rather than context - the inline Extended Context overlay
    /// starts to their right (see `overlayLeadingInset`) instead of
    /// spanning the literal full row width as it did in 6.6.
    ///
    /// All three, not just `doc`: the user's report named the structural
    /// attribute column, but a paragraph starting at x=0 runs over a
    /// visible line-group number just as badly, and over the disclosure
    /// triangle it would break collapsing outright.
    private static let leadingMetadataColumns: Set<Column> = [.disclosure, .group, .doc]

    /// A disclosure triangle whose state mirrors whether `rowID` is
    /// currently expanded. `tag` carries the row id through to
    /// `disclosureToggled` - the cheapest way to get it back, since a
    /// diffable data source hands cells out per row id anyway.
    private func makeDisclosureCell(rowID: Int) -> NSView {
        let button = NSButton()
        button.bezelStyle = .disclosure
        button.setButtonType(.onOff)
        button.title = ""
        button.tag = rowID
        button.state = expandedRowIDs.contains(rowID) ? .on : .off
        button.target = self
        button.action = #selector(disclosureToggled(_:))
        button.setAccessibilityLabel(expansionShowsArcs ? "Dependency arcs" : "Extended context")
        let container = NSView()
        button.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(button)
        // Top-aligned on an expanded row, whose cell is as tall as the
        // whole wrapped paragraph - centering there would strand the
        // triangle halfway down a tall row, far from the line it belongs
        // to. A collapsed row is one line tall, so centering is right.
        let vertical = expandedTrees[rowID] != nil
            ? button.centerYAnchor.constraint(equalTo: container.topAnchor, constant: tableView.rowHeight / 2)
            : expandedRowIDs.contains(rowID)
            ? button.topAnchor.constraint(equalTo: container.topAnchor, constant: 2)
            : button.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        NSLayoutConstraint.activate([
            button.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            vertical,
        ])
        return container
    }

    @objc private func disclosureToggled(_ sender: NSButton) {
        if expansionShowsArcs {
            toggleArcs(for: sender.tag)
        } else {
            toggleInlineExtendedContext(for: sender.tag)
        }
    }

    /// Opens or closes the dependency arcs under `row` (docs/trees.md, "Arcs as the line's expansion"); several at
    /// once by the same rule as the inline extended context.
    private func toggleArcs(for row: Int) {
        guard row >= 0, row < document.rowCount else { return }
        if expandedRowIDs.contains(row) {
            expandedRowIDs.remove(row)
            expandedTrees[row] = nil
            expandedContexts[row] = nil
            applyExpansionChange(affected: [row])
            return
        }
        Task { @MainActor in
            do {
                let trees = try await document.sentenceTrees(at: row)
                guard row >= 0, row < document.rowCount, !trees.isEmpty else { return }
                var changed = [row]
                if !allowsMultipleExtendedContexts {
                    changed.append(contentsOf: expandedRowIDs.filter { $0 != row })
                    expandedRowIDs.removeAll()
                    expandedContexts.removeAll()
                    expandedTrees.removeAll()
                }
                expandedRowIDs.insert(row)
                expandedTrees[row] = trees
                applyExpansionChange(affected: changed)
            } catch {
                self.showErrorAlert(error)
            }
        }
    }

    @objc private func toggleArcsOfClickedRow(_ sender: Any?) {
        toggleArcs(for: tableView.clickedRow)
    }

    /// Toggles the inline "Extended Context" expansion for `row` - see
    /// `AppSettings.extendedContextDisplayMode`. Re-triggering an
    /// already-expanded row always collapses it, whichever trigger was
    /// used (context menu, double-click, or the 6.6a disclosure triangle).
    ///
    /// Expanding a *different* row depends on
    /// `allowMultipleExtendedContexts`: with it on, the new row joins the
    /// existing expansions; with it off, they all collapse first, which is
    /// exactly 6.6's single-expansion behavior.
    private func toggleInlineExtendedContext(for row: Int) {
        guard row >= 0, row < document.rowCount else { return }
        if expandedRowIDs.contains(row) {
            expandedRowIDs.remove(row)
            expandedContexts[row] = nil
            expandedTrees[row] = nil
            applyExpansionChange(affected: [row])
            return
        }
        Task { @MainActor in
            do {
                let context = try await document.extendedContext(at: row)
                // Re-checked after the await, not before: the row could
                // have been collapsed (or the whole table replayed) while
                // the fetch was in flight.
                guard row >= 0, row < document.rowCount else { return }
                var changed = [row]
                if !allowsMultipleExtendedContexts {
                    changed.append(contentsOf: expandedRowIDs.filter { $0 != row })
                    expandedRowIDs.removeAll()
                    expandedContexts.removeAll()
                    expandedTrees.removeAll()
                }
                expandedRowIDs.insert(row)
                expandedContexts[row] = context
                applyExpansionChange(affected: changed)
            } catch {
                self.showErrorAlert(error)
            }
        }
    }

    /// Collapses every inline expansion, refreshing whichever rows were
    /// affected. Used by `refresh(animated:)` (a replay renumbers row ids,
    /// so an expansion no longer refers to a meaningful line) and by
    /// `settingsDidChange` when multi-expansion is switched off while more
    /// than one row is open.
    private func collapseAllExpansions() {
        guard !expandedRowIDs.isEmpty else { return }
        let previously = Array(expandedRowIDs)
        expandedRowIDs.removeAll()
        expandedContexts.removeAll()
        expandedTrees.removeAll()
        for row in previously {
            guard let rowView = tableView.rowView(atRow: row, makeIfNecessary: false) else { continue }
            applyOverlay(to: rowView, row: row)
        }
        tableView.noteHeightOfRows(withIndexesChanged: IndexSet(previously))
    }

    /// Common tail of every expand/collapse transition: resize the
    /// affected row(s), swap their column cells between blank/normal
    /// content, and add/remove the overlay on whichever row view(s) are
    /// currently on-screen for them (a row that's scrolled out of view
    /// has no row view yet - `tableView(_:didAdd:forRow:)` covers that
    /// case once it scrolls back in, reading the by-then-current
    /// `expandedRowID`/`expandedContext`).
    private func applyExpansionChange(affected rows: [Int]) {
        guard !rows.isEmpty else { return }
        let indexes = IndexSet(rows)
        tableView.noteHeightOfRows(withIndexesChanged: indexes)
        tableView.reloadData(forRowIndexes: indexes, columnIndexes: IndexSet(0..<tableView.numberOfColumns))
        for row in rows {
            guard let rowView = tableView.rowView(atRow: row, makeIfNecessary: false) else { continue }
            applyOverlay(to: rowView, row: row)
        }
    }

    /// Adds, updates, or removes the inline Extended Context overlay on
    /// `rowView` depending on whether `row` is currently expanded -
    /// idempotent, since it's called both eagerly (see
    /// `applyExpansionChange`) and passively whenever AppKit hands back
    /// a row view (`tableView(_:didAdd:forRow:)`), including a recycled
    /// one that may already carry a stale overlay from a different row.
    ///
    /// That recycling case matters more now than it did in 6.6: with
    /// several rows expandable at once, a recycled row view is more likely
    /// to arrive carrying an overlay, and both "was expanded, now isn't"
    /// and "was expanded, still is but for a *different* row's text" have
    /// to resolve correctly. Keying every branch off `expandedContexts[row]`
    /// (never off remembered per-view state) is what makes that safe.
    private func applyOverlay(to rowView: NSTableRowView, row: Int) {
        applyArcsOverlay(to: rowView, row: row)
        let existing = rowView.subviews.compactMap { $0 as? ExtendedContextOverlayField }.first
        guard expandedRowIDs.contains(row), let context = expandedContexts[row] else {
            existing?.removeFromSuperview()
            return
        }
        let overlay = existing ?? makeOverlayField(in: rowView)
        overlay.attributedStringValue = KWICCellView.extendedContextParagraph(
            before: context.before, match: context.match, after: context.after,
            language: contextLanguage(context.all), matchNodes: context.matchNodes)
        // Re-applied on every call, not just at creation: the structural
        // attribute column can be shown/hidden or dragged wider at any
        // time, and a recycled overlay carries the previous row's inset.
        overlay.leadingInset?.constant = overlayLeadingInset()
    }

    /// The dependency arcs under a row whose arcs are open (`expandedTrees`), in a scroll view as wide as the line
    /// right of the metadata columns, scrolling sideways for a long sentence; removed from any other row view (a
    /// recycled one may carry another row's).
    private func applyArcsOverlay(to rowView: NSTableRowView, row: Int) {
        let existing = rowView.subviews.compactMap { $0 as? DependencyArcsOverlay }.first
        guard expandedRowIDs.contains(row), let trees = expandedTrees[row] else {
            existing?.removeFromSuperview()
            return
        }
        let overlay = existing ?? makeArcsOverlay(in: rowView)
        overlay.arcs.language = document.row(at: row)?.language ?? document.typography.language
        overlay.arcs.colourNodes = !nodeNamesForColouring().isEmpty
        let isNew = overlay.arcs.trees != trees
        overlay.arcs.trees = trees
        overlay.arcs.frame.size = overlay.arcs.intrinsicContentSize
        let leading = overlayLeadingInset()
        overlay.leadingInset?.constant = leading
        overlay.topInset?.constant = tableView.rowHeight
        // The tree's middle under the middle of the Match column, as near as fits; a sentence wider than the line starts
        // with its hit there.
        overlay.clip.documentX = nil
        overlay.clip.wideDocumentX = overlay.arcs.matchCentreX
        let kwic = tableView.column(withIdentifier: .init(Column.kwic.rawValue))
        overlay.clip.targetX = kwic >= 0 ? tableView.rect(ofColumn: kwic).midX - leading : nil
        if isNew { overlay.needsAnchor = true }
        overlay.needsLayout = true
    }

    private func makeArcsOverlay(in rowView: NSTableRowView) -> DependencyArcsOverlay {
        let overlay = DependencyArcsOverlay()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        rowView.addSubview(overlay)
        let leading = overlay.leadingAnchor.constraint(equalTo: rowView.leadingAnchor, constant: overlayLeadingInset())
        let top = overlay.topAnchor.constraint(equalTo: rowView.topAnchor, constant: tableView.rowHeight)
        overlay.leadingInset = leading
        overlay.topInset = top
        NSLayoutConstraint.activate([
            leading, top,
            overlay.trailingAnchor.constraint(equalTo: rowView.trailingAnchor, constant: -8),
            overlay.bottomAnchor.constraint(equalTo: rowView.bottomAnchor, constant: -2),
        ])
        return overlay
    }

    /// Where the inline paragraph starts, measured from the row view's
    /// leading edge - far enough right to clear the metadata columns (see
    /// `leadingMetadataColumns`) so it doesn't render over the structural
    /// attribute value, the line-group number, or the disclosure triangle.
    private func overlayLeadingInset() -> CGFloat {
        let widths = tableView.tableColumns
            .filter { column in
                guard let kind = Column(rawValue: column.identifier.rawValue) else { return false }
                return Self.leadingMetadataColumns.contains(kind) && !column.isHidden
            }
            .map(\.width)
        return Self.overlayLeadingInset(visibleMetadataColumnWidths: widths)
    }

    /// The arithmetic behind `overlayLeadingInset()`, split out as a pure
    /// function so it can be unit-tested without an `NSTableView` (see
    /// `ExtendedContextOverlayInsetTests`) - AppKit column geometry is
    /// otherwise only reachable from a live, laid-out window.
    ///
    /// `NSTableView` puts `intercellSpacing.width` between columns, so a
    /// visible metadata column occupies its own width plus that gap; the
    /// trailing `textPadding` then matches the 8pt the overlay has always
    /// used against the row's leading edge, keeping the paragraph from
    /// butting up against the column to its left.
    static func overlayLeadingInset(
        visibleMetadataColumnWidths widths: [CGFloat],
        intercellSpacing: CGFloat = 3,
        textPadding: CGFloat = 8
    ) -> CGFloat {
        guard !widths.isEmpty else { return textPadding }
        return widths.reduce(0) { $0 + $1 + intercellSpacing } + textPadding
    }

    private func makeOverlayField(in rowView: NSTableRowView) -> ExtendedContextOverlayField {
        let field = ExtendedContextOverlayField(wrappingLabelWithString: "")
        field.isSelectable = false
        field.isEditable = false
        field.drawsBackground = false
        field.maximumNumberOfLines = 0
        field.translatesAutoresizingMaskIntoConstraints = false
        rowView.addSubview(field)
        let leading = field.leadingAnchor.constraint(
            equalTo: rowView.leadingAnchor, constant: overlayLeadingInset())
        field.leadingInset = leading
        NSLayoutConstraint.activate([
            leading,
            field.trailingAnchor.constraint(equalTo: rowView.trailingAnchor, constant: -8),
            field.topAnchor.constraint(equalTo: rowView.topAnchor, constant: 4),
            field.bottomAnchor.constraint(equalTo: rowView.bottomAnchor, constant: -4),
        ])
        return field
    }

    /// Attribute-name completion for the corpus this document is querying
    /// (6.8). Deliberately the corpus, not the subcorpus: a subcorpus
    /// restricts which *hits* come back, not which attributes exist.
    ///
    /// Re-checked on every `refresh`, not just once in `viewDidLoad`: a new
    /// document's window loads while it's still untitled (empty
    /// `corpusName`), and the corpus is only chosen afterwards in the New
    /// Concordance sheet - so a one-time setup left the query bar without
    /// attribute names for every document created with Cmd-N.
    private func updateCompletionProvider() {
        let corpusName = document.corpusName
        guard corpusName != completionCorpusName else { return }
        completionCorpusName = corpusName
        queryField.completionProvider = corpusName.isEmpty ? nil : CQLCompletionProvider(corpusName: corpusName)
    }

    private func refresh(animated: Bool = true) {
        updateCompletionProvider()
        updateMetadataMenu()
        if queryField.text != document.initialQuery {
            queryField.text = document.initialQuery
        }
        // A real replay (as opposed to a display-only refetch, e.g. after
        // a settings change - see `settingsDidChange`, which calls
        // `tableView.reloadData()` directly rather than through here) can
        // renumber/reorder row ids, so any inline Extended Context
        // expansion no longer refers to a meaningful row.
        if animated {
            collapseAllExpansions()
        }
        // Whether the corpus has trees is known once the search has run.
        updateDisclosureColumn()
        showStatus(document.status)
        cancelHintLabel.isHidden = !document.isSearching
        // Rows are read from the engine a window at a time (`ConcordanceDocument.row(at:)`), so the table
        // is told only how many there are.
        updateGroupColumn()
        tableView.reloadData()
        if animated { tableView.scrollRowToVisible(0) }
        windowController?.updateToolbarState(hasLineGroups: document.hasLineGroups, viewMode: document.viewMode)
        syncSortIndicators()
        // If the Operations popover is open, its line-group rows are sourced
        // from the engine's line groups (see `updateOperationsPopover`), which only
        // becomes current once the async replay triggered by a remove/clear
        // actually finishes - i.e. right here, not at the moment the button
        // was clicked. Without this, the popover shows stale line-group
        // counts until some *later* action happens to refresh it.
        if let activeOperationsPopover {
            updateOperationsPopover(activeOperationsPopover)
        }
    }

    // MARK: - Row context menu

    private func setUpContextMenu() {
        let menu = NSMenu()
        menu.delegate = self
        tableView.menu = menu
    }

    private func targetedRows() -> IndexSet {
        let clicked = tableView.clickedRow
        guard clicked >= 0 else { return [] }
        return tableView.selectedRowIndexes.contains(clicked) ? tableView.selectedRowIndexes : [clicked]
    }

    @objc private func assignLineGroup(_ sender: NSMenuItem) {
        // Each selected row still becomes its own `.setLineGroup` operation
        // in the persisted chain, but as one batched operations-chain update
        // (see `performSetLineGroups`) - appending them one at a time here
        // used to fire one overlapping `replay()` per row and crash the
        // engine on a multi-row selection.
        document.performSetLineGroups(Array(targetedRows()), group: sender.tag)
    }

    @objc private func copySelection(_ sender: Any) {
        let row = tableView.clickedRow
        guard let line = document.row(at: row)?.line else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("\(line.left)\t\(line.kwic)\t\(line.right)", forType: .string)
    }

    @objc private func showDocumentInfo(_ sender: Any) {
        let row = tableView.clickedRow
        guard row >= 0, row < document.rowCount else { return }
        Task { @MainActor in
            do {
                let info = try await document.structuralInfo(at: row)
                let alert = NSAlert()
                alert.messageText = "Document Info"
                alert.informativeText = info.isEmpty
                    ? "No structural attribute values for this line."
                    : info.map { "\($0.structure).\($0.attribute): \($0.value)" }.joined(separator: "\n")
                alert.runModal()
            } catch {
                self.showErrorAlert(error)
            }
        }
    }

    /// Row context-menu action, same single-clicked-row precedent as
    /// `showDocumentInfo` right above - matches the user's "if only one
    /// selected" framing for Extended Context, since a right-click
    /// context menu already only ever targets one row. Branches on
    /// `AppSettings.extendedContextDisplayMode`: `.sheet` is the original
    /// popup; `.inline` expands the row itself in place instead.
    @objc private func showExtendedContext(_ sender: Any) {
        let row = tableView.clickedRow
        guard row >= 0, row < document.rowCount else { return }
        // With the arcs as the line's expansion, the extended context is always the window's.
        guard AppSettings.shared.extendedContextDisplayMode == .inline, !expansionShowsArcs else {
            openExtendedContextWindow(for: row)
            return
        }
        toggleInlineExtendedContext(for: row)
    }

    /// View > Show Tree: the selected line's extended context window, showing its sentence's tree (docs/trees.md, step 3).
    /// With several lines selected, the first.
    @objc func showTree(_ sender: Any?) {
        guard let row = tableView.selectedRowIndexes.first, row < document.rowCount, document.hasDependencies else { return }
        openExtendedContextWindow(for: row, showing: .tree)
    }

    /// The extended context window for a line, showing the passage or (a corpus with dependencies) a drawing.
    /// `display` nil: as set in Settings > Trees (in a corpus with dependencies; else the text).
    /// The status line, with the whole text as its tooltip for when it is cut short.
    private func showStatus(_ status: String) {
        statusLabel.stringValue = status
        statusLabel.toolTip = status.isEmpty ? nil : status
    }

    private func openExtendedContextWindow(for row: Int, showing display: ExtendedContextDisplay? = nil) {
        Task { @MainActor in
            do {
                let text = try await document.extendedContext(at: row)
                let info = try await document.extendedContextInfo(at: row)
                // Unless several are allowed (6.6a), a new Extended
                // Context replaces the open one instead of stacking -
                // matching what the sheet it replaced could do, and
                // what inline mode does in the same setting. Only
                // Extended Context windows are closed: Collocations/
                // Frequency share `auxiliaryWindowControllers` but
                // aren't governed by this setting.
                if !allowsMultipleExtendedContexts {
                    closeExtendedContextWindows()
                }
                let document = self.document
                let controller = ExtendedContextWindowController(
                    info: info, before: text.before, match: text.match, after: text.after, matchNodes: text.matchNodes,
                    source: document.analysisSource(), language: self.contextLanguage(text.all),
                    trees: document.hasDependencies ? { try await document.sentenceTrees(at: row) } : nil,
                    colourNodes: !self.nodeNamesForColouring().isEmpty)
                // What it shows, and its size for that, before it is seen.
                let shown = document.hasDependencies ? display ?? AppSettings.shared.extendedContextOpensOn : .text
                if let content = controller.contentViewController as? ExtendedContextDetailViewController {
                    await content.show(shown)
                }
                show(controller)
            } catch {
                self.showErrorAlert(error)
            }
        }
    }

    /// Closes any open Extended Context windows. `show(_:)`'s
    /// `willCloseNotification` observer is what actually drops them from
    /// `auxiliaryWindowControllers`, so this doesn't prune the array
    /// itself. `close()` posts that notification *synchronously*, so the
    /// observer mutates `auxiliaryWindowControllers` mid-loop - safe only
    /// because Swift's array value semantics mean `for ... in` walks the
    /// value captured when the loop began, not the live property.
    private func closeExtendedContextWindows() {
        for controller in auxiliaryWindowControllers where controller is ExtendedContextWindowController {
            controller.close()
        }
    }
}

extension ConcordanceViewController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int { document.rowCount }
}

extension ConcordanceViewController: NSTableViewDelegate {
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        makeCell(for: tableColumn, rowID: row)
    }

    /// Rows that were not loaded when they were drawn have arrived: redraw the ones on screen.
    fileprivate func rowsArrived(_ range: Range<Int>) {
        let visible = tableView.rows(in: tableView.visibleRect)
        guard visible.length > 0 else { return }
        let arrived = range.clamped(to: visible.location..<(visible.location + visible.length))
        guard !arrived.isEmpty else { return }
        tableView.reloadData(forRowIndexes: IndexSet(integersIn: arrived),
                             columnIndexes: IndexSet(0..<tableView.numberOfColumns))
    }

    /// Only an expanded row (inline Extended Context - see
    /// `expandedRowIDs`) ever differs from `tableView.rowHeight`; sized to
    /// how tall its paragraph needs to be at the row's *current* width
    /// (kept correct across window resizes by `columnDidResize`, since
    /// Left/Right auto-growing changes the table's own width too).
    ///
    /// The available width now subtracts the metadata columns the overlay
    /// no longer covers (6.6a item 2) - otherwise a row with the
    /// structural attribute column showing would be measured wider than
    /// the paragraph actually gets to be, and come out too short.
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        if expandedRowIDs.contains(row), let trees = expandedTrees[row] {
            let language = document.row(at: row)?.language ?? document.typography.language
            // The arcs, and room for a horizontal scroller should the sentence be wider than the line.
            return tableView.rowHeight + SentenceArcsView.height(for: trees, language: language) + 2 + NSScroller.scrollerWidth(
                for: .regular, scrollerStyle: NSScroller.preferredScrollerStyle) * (NSScroller.preferredScrollerStyle == .legacy ? 1 : 0)
        }
        guard expandedRowIDs.contains(row), let context = expandedContexts[row] else {
            return tableView.rowHeight
        }
        let paragraph = KWICCellView.extendedContextParagraph(
            before: context.before, match: context.match, after: context.after,
            language: contextLanguage(context.all), matchNodes: context.matchNodes)
        let available = tableView.bounds.width - overlayLeadingInset() - 8
        let height = KWICCellView.extendedContextHeight(for: paragraph, width: max(available, 100))
        return max(tableView.rowHeight, height + 8)
    }

    /// The passive counterpart to `applyExpansionChange`'s eager overlay
    /// management - fires whenever AppKit hands back a row view,
    /// including one newly scrolled into view (never touched by
    /// `applyExpansionChange`, since it wasn't on-screen yet) or a
    /// recycled one that used to represent a different, possibly
    /// still-expanded row.
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        applyOverlay(to: rowView, row: row)
    }
}

/// Marker subclass so the inline Extended Context overlay (one
/// continuous paragraph spanning everything right of the metadata columns
/// - see `applyOverlay`) can be found among a recycled `NSTableRowView`'s
/// subviews and removed/reused, without separate tagging or
/// associated-object bookkeeping. It also carries its own leading
/// constraint, since that inset is recomputed whenever the structural
/// attribute column appears, disappears, or is resized.
private final class ExtendedContextOverlayField: NSTextField {
    var leadingInset: NSLayoutConstraint?
}

/// The dependency arcs under a row (`applyArcsOverlay`): a scroll view that scrolls a long sentence sideways, found
/// among a recycled row view's subviews by its class, as the extended-context overlay is.
private final class DependencyArcsOverlay: NSScrollView {
    let arcs = SentenceArcsView()
    let clip = AnchoredClipView()
    var leadingInset: NSLayoutConstraint?
    var topInset: NSLayoutConstraint?
    /// New trees: scroll a long sentence so its hit is under the line's match, once the overlay has its width.
    var needsAnchor = false

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        hasHorizontalScroller = true
        hasVerticalScroller = false
        autohidesScrollers = true
        clip.drawsBackground = false
        contentView = clip
        documentView = arcs
    }

    override func tile() {
        super.tile()
        guard needsAnchor, clip.bounds.width > 0 else { return }
        needsAnchor = false
        clip.scrollToAnchor()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

extension ConcordanceViewController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard tableView.clickedRow >= 0 else { return }

        let groupSubmenu = NSMenu()
        for number in 1...9 {
            let item = NSMenuItem(title: "Group \(number)", action: #selector(assignLineGroup(_:)), keyEquivalent: "")
            item.tag = number
            item.target = self
            groupSubmenu.addItem(item)
        }
        groupSubmenu.addItem(.separator())
        let noneItem = NSMenuItem(title: "None", action: #selector(assignLineGroup(_:)), keyEquivalent: "")
        noneItem.tag = 0
        noneItem.target = self
        groupSubmenu.addItem(noneItem)

        let groupItem = NSMenuItem(title: "Assign to Line Group", action: nil, keyEquivalent: "")
        groupItem.submenu = groupSubmenu
        menu.addItem(groupItem)

        menu.addItem(.separator())
        let copyItem = NSMenuItem(title: "Copy", action: #selector(copySelection(_:)), keyEquivalent: "")
        copyItem.target = self
        menu.addItem(copyItem)

        menu.addItem(.separator())
        let infoItem = NSMenuItem(title: "Document Info…", action: #selector(showDocumentInfo(_:)), keyEquivalent: "")
        infoItem.target = self
        menu.addItem(infoItem)
        let extendedContextItem = NSMenuItem(
            title: "Extended Context…", action: #selector(showExtendedContext(_:)), keyEquivalent: "")
        extendedContextItem.target = self
        menu.addItem(extendedContextItem)
        if expansionShowsArcs {
            let arcsItem = NSMenuItem(
                title: expandedTrees[tableView.clickedRow] != nil ? "Hide Dependency Arcs" : "Show Dependency Arcs",
                action: #selector(toggleArcsOfClickedRow(_:)), keyEquivalent: "")
            arcsItem.target = self
            menu.addItem(arcsItem)
        }
    }
}

// MARK: - Cancelling a search

extension ConcordanceViewController: NSMenuItemValidation {
    /// Query > Cancel Search (\u{2318}.): aborts the running search.
    @objc func cancelSearch(_ sender: Any?) {
        document.cancelSearch()
    }

    /// The standard key bindings turn \u{2318}. and Esc into `cancelOperation:`
    /// for a focused text view, which passes it up the responder chain when
    /// it has nothing to cancel itself (a completion list). A second route to
    /// Cancel Search besides the menu's key equivalent; with no search
    /// running it's passed on unchanged.
    override func cancelOperation(_ sender: Any?) {
        if document.isSearching {
            document.cancelSearch()
        } else {
            super.cancelOperation(sender)
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(cancelSearch(_:)):
            return document.isSearching
        case #selector(showTree(_:)):
            return document.hasDependencies && !tableView.selectedRowIndexes.isEmpty
        case #selector(toggleQueryTree(_:)):
            menuItem.state = AppSettings.shared.showsQueryTree ? .on : .off
            return true
        // Operations on the result: not while line groups are in play (as in the toolbar).
        case #selector(sortTapped(_:)), #selector(shuffleTapped(_:)), #selector(sampleTapped(_:)):
            return !document.hasLineGroups
        default:
            return true
        }
    }
}

#if DEBUG
// MARK: Screenshots for the help book (ScreenshotHook)

extension ConcordanceViewController {
    /// What a click would do on the selected line, for the help book's screenshots: `arcsWindow` (its extended
    /// context window on Arcs), `treeWindow` (on Tree), `textWindow` (on Text), `expandArcs` (its arcs under the line). False: not one of these.
    func performScreenshotAction(_ name: String) -> Bool {
        guard let row = tableView.selectedRowIndexes.first else { return false }
        switch name {
        case "treeWindow": openExtendedContextWindow(for: row, showing: .tree)
        case "arcsWindow": openExtendedContextWindow(for: row, showing: .arcs)
        case "textWindow": openExtendedContextWindow(for: row, showing: .text)
        case "expandArcs": toggleArcs(for: row)
        default: return false
        }
        return true
    }
}
#endif
