import AppKit
import KorporaEngine

/// A word picked in a dependency drawing (`SentenceArcsView`, `SentenceTreeView`): which sentence of the hit, which word.
struct TokenSelection: Equatable {
    var sentence: Int
    var token: Int
}

/// The node inspector (docs/trees.md, "What we take from it"): the attributes of the word picked in the arcs or the tree,
/// in a table of names and values. The word's place, form, lemma, tags, relation and head first, then any other attribute
/// by name; `feats` opens into a row for each feature. "Hide empty", on by default, leaves out what the word has no value
/// for. The extended context window shows it beside the drawing while a word is picked.
final class TokenInspectorView: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate {
    /// A row: an attribute and its value, or a group (`feats`) of them.
    final class Item: NSObject {
        let name: String
        let value: String
        let children: [Item]
        init(name: String, value: String, children: [Item] = []) {
            self.name = name
            self.value = value
            self.children = children
        }
    }

    let titleLabel = NSTextField(labelWithString: "")
    let outlineView = NSOutlineView()
    let hideEmptyCheckbox = NSButton(checkboxWithTitle: "Hide empty", target: nil, action: nil)
    private(set) var items: [Item] = []
    private var tree: SentenceTree?
    private var index = 0

    /// The order the usual attributes come in; any other follows by name.
    private static let leading = ["form", "lemma", "upos", "xpos", "deprel"]

    override init(frame: NSRect) {
        super.init(frame: frame)
        titleLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        titleLabel.lineBreakMode = .byTruncatingTail
        for (identifier, title, width) in [("name", "Attribute", 90.0), ("value", "Value", 140.0)] {
            let column = NSTableColumn(identifier: .init(identifier))
            column.title = title
            column.width = width
            outlineView.addTableColumn(column)
        }
        outlineView.outlineTableColumn = outlineView.tableColumns[0]
        outlineView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outlineView.style = .plain
        outlineView.usesAlternatingRowBackgroundColors = true
        outlineView.dataSource = self
        outlineView.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = outlineView
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        hideEmptyCheckbox.state = .on
        hideEmptyCheckbox.target = self
        hideEmptyCheckbox.action = #selector(hideEmptyChanged)
        hideEmptyCheckbox.controlSize = .small
        hideEmptyCheckbox.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        for view in [titleLabel, scroll, hideEmptyCheckbox] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            hideEmptyCheckbox.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            hideEmptyCheckbox.leadingAnchor.constraint(equalTo: leadingAnchor),
            hideEmptyCheckbox.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Word inspector")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Shows the word `index` of `tree`.
    func show(_ tree: SentenceTree, token index: Int) {
        self.tree = tree
        self.index = index
        titleLabel.stringValue = "\u{201C}\(tree.tokens[index].form)\u{201D}, word \(index + 1) of \(tree.tokens.count)"
        reload()
    }

    @objc private func hideEmptyChanged() { reload() }

    private func reload() {
        guard let tree else { return }
        items = Self.items(for: index, in: tree, hidingEmpty: hideEmptyCheckbox.state == .on)
        outlineView.reloadData()
        outlineView.expandItem(nil, expandChildren: true)
    }

    /// The rows for word `index`: its place, the usual attributes, its head, the others by name; `feats` a group.
    static func items(for index: Int, in tree: SentenceTree, hidingEmpty: Bool) -> [Item] {
        let token = tree.tokens[index]
        var attributes = token.attributes
        attributes["form"] = token.form
        attributes["deprel"] = token.relation
        var rows = [Item(name: "id", value: String(index + 1))]
        if let sentence = tree.sentenceID { rows.append(Item(name: "sentence", value: sentence)) }
        for name in leading { rows.append(Item(name: name, value: attributes[name] ?? "")) }
        rows.append(Item(name: "head", value: token.head.map { "\(tree.tokens[$0].form) (\($0 + 1))" }
                         ?? (tree.isValid ? "root" : "")))
        let feats = attributes["feats"] ?? ""
        let features = feats == "_" ? [] : feats.split(separator: "|").map { pair -> Item in
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            return Item(name: parts[0], value: parts.count > 1 ? parts[1] : "")
        }
        rows.append(Item(name: "feats", value: features.isEmpty ? feats : "", children: features))
        for name in attributes.keys.sorted() where !leading.contains(name) && name != "feats" {
            rows.append(Item(name: name, value: attributes[name] ?? ""))
        }
        guard hidingEmpty else { return rows }
        return rows.filter { !$0.children.isEmpty || !($0.value.isEmpty || $0.value == "_") }
    }

    // MARK: The outline

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? Item)?.children.count ?? items.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? Item)?.children[index] ?? items[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        !((item as? Item)?.children.isEmpty ?? true)
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? Item else { return nil }
        let isName = tableColumn?.identifier.rawValue == "name"
        let field = NSTextField(labelWithString: isName ? item.name : item.value)
        field.font = isName ? .boldSystemFont(ofSize: NSFont.smallSystemFontSize) : .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.lineBreakMode = .byTruncatingTail
        field.isSelectable = !isName
        field.toolTip = isName ? nil : item.value
        return field
    }
}
