import Cocoa

/// Settings > Trees (docs/trees.md): how the dependency arcs and trees are drawn, under a concordance line and in the
/// extended context window. The arcs' style, the attributes under each word (the arcs and the tree each their own;
/// the form is always the first line), and the colours (`TreeColors`). Whether a line expands to its arcs is a
/// concordance setting (Settings > Concordance, "Expanding a line shows").
final class TreesSettingsViewController: NSViewController, NSTextFieldDelegate {
    let arcStyleControl = NSSegmentedControl(labels: ArcStyle.allCases.map(\.title), trackingMode: .selectOne,
                                             target: nil, action: nil)
    let opensOnControl = NSSegmentedControl(labels: ["Text", "Arcs", "Tree"], trackingMode: .selectOne,
                                            target: nil, action: nil)
    let cornerSlider = NSSlider(value: 0, minValue: 0, maxValue: AppSettings.maximumArcCornerRadius, target: nil, action: nil)
    private let cornerValueLabel = NSTextField(labelWithString: "")
    let arcLabelsField = NSTextField(string: "")
    let treeLabelsField = NSTextField(string: "")
    /// Words, labels, relations, edges, nodes.
    let colorWells = (0..<5).map { _ in NSColorWell() }
    private static let colorTitles = ["Words", "Labels", "Relations", "Edges", "Nodes"]

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 368))

        let opensOnLabel = NSTextField(labelWithString: "Extended context opens on:")
        opensOnControl.segmentStyle = .texturedRounded
        opensOnControl.target = self
        opensOnControl.action = #selector(opensOnChanged)
        opensOnControl.toolTip = "What the extended context window shows when you double-click a line in a corpus with "
            + "dependencies: the passage, the arcs or the tree. Its header switches between them."

        let styleLabel = NSTextField(labelWithString: "Arc style:")
        arcStyleControl.segmentStyle = .texturedRounded
        arcStyleControl.target = self
        arcStyleControl.action = #selector(arcStyleChanged)
        arcStyleControl.setToolTip("Straight up, across and down, the corners rounded as set below.", forSegment: 0)
        arcStyleControl.setToolTip("Half ellipses: a short arc about half a circle, a long one flatter.", forSegment: 2)
        arcStyleControl.setToolTip("Straight sides leaning in a little, so the arcs on a word meet in it without merging; "
            + "the corners rounded as set below.", forSegment: 1)
        let cornerLabel = NSTextField(labelWithString: "Corner radius:")
        cornerSlider.target = self
        cornerSlider.action = #selector(cornerRadiusChanged)
        cornerSlider.numberOfTickMarks = 7
        cornerSlider.toolTip = "How round the corners of the square and slanted arcs are: 0 is a sharp corner. An arc\u{2019}s "
            + "own height and length can make it rounder than that, never less round."
        cornerValueLabel.textColor = .secondaryLabelColor
        cornerValueLabel.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        let underTitle = NSTextField(labelWithString: "Under each word:")
        underTitle.font = .boldSystemFont(ofSize: 12)
        let arcLabel = NSTextField(labelWithString: "Arcs:")
        let treeLabel = NSTextField(labelWithString: "Tree:")
        let hint = NSTextField(wrappingLabelWithString:
            "Attributes, separated by commas, each a line under the word\u{2019}s form: upos, xpos, lemma, feats, deprel "
                + "(the relation), \u{2026} In the arcs the relation is on the arc already.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        for field in [arcLabelsField, treeLabelsField] {
            field.delegate = self
            field.placeholderString = "none"
        }

        let colorsTitle = NSTextField(labelWithString: "Colors:")
        colorsTitle.font = .boldSystemFont(ofSize: 12)
        let colorStack = NSStackView()
        colorStack.spacing = 12
        colorStack.alignment = .top
        let tips = ["The words (a matched word is in the match\u{2019}s colour or its query token\u{2019}s)",
                    "The attributes under a word, but the relation",
                    "The relations: on the arcs, and under a word wherever deprel is chosen",
                    "The arcs and the tree\u{2019}s edges (between two matched words, the match\u{2019}s colour)",
                    "The tree\u{2019}s nodes (a matched word\u{2019}s, its own colour)"]
        for (index, well) in colorWells.enumerated() {
            well.target = self
            well.action = #selector(colorChanged)
            well.toolTip = tips[index]
            well.setAccessibilityLabel("Tree \(Self.colorTitles[index].lowercased()) color")
            well.widthAnchor.constraint(equalToConstant: 38).isActive = true
            let caption = NSTextField(labelWithString: Self.colorTitles[index])
            caption.font = .systemFont(ofSize: 10)
            caption.textColor = .secondaryLabelColor
            let column = NSStackView(views: [well, caption])
            column.orientation = .vertical
            column.spacing = 2
            colorStack.addArrangedSubview(column)
        }
        let defaultsButton = NSButton(title: "Defaults", target: self, action: #selector(resetColors))
        defaultsButton.toolTip = "The default colours, which follow light and dark. Whatever the colours, one that would look "
            + "like the match\u{2019}s or a query token\u{2019}s gives way to another."
        let colorHint = NSTextField(wrappingLabelWithString:
            "A colour too close to the match\u{2019}s or a query token\u{2019}s is replaced by another where they meet.")
        colorHint.font = .systemFont(ofSize: 11)
        colorHint.textColor = .secondaryLabelColor

        let views: [NSView] = [opensOnLabel, opensOnControl, styleLabel, arcStyleControl, cornerLabel, cornerSlider, cornerValueLabel, underTitle, arcLabel, arcLabelsField, treeLabel, treeLabelsField,
                               hint, colorsTitle, colorStack, defaultsButton, colorHint]
        for v in views {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }

        NSLayoutConstraint.activate([
            opensOnLabel.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            opensOnLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            opensOnControl.centerYAnchor.constraint(equalTo: opensOnLabel.centerYAnchor),
            opensOnControl.leadingAnchor.constraint(equalTo: opensOnLabel.trailingAnchor, constant: 8),

            styleLabel.topAnchor.constraint(equalTo: opensOnLabel.bottomAnchor, constant: 18),
            styleLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            arcStyleControl.centerYAnchor.constraint(equalTo: styleLabel.centerYAnchor),
            arcStyleControl.leadingAnchor.constraint(equalTo: styleLabel.trailingAnchor, constant: 8),

            cornerLabel.topAnchor.constraint(equalTo: styleLabel.bottomAnchor, constant: 16),
            cornerLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            cornerSlider.centerYAnchor.constraint(equalTo: cornerLabel.centerYAnchor),
            cornerSlider.leadingAnchor.constraint(equalTo: cornerLabel.trailingAnchor, constant: 8),
            cornerSlider.widthAnchor.constraint(equalToConstant: 160),
            cornerValueLabel.centerYAnchor.constraint(equalTo: cornerLabel.centerYAnchor),
            cornerValueLabel.leadingAnchor.constraint(equalTo: cornerSlider.trailingAnchor, constant: 8),

            underTitle.topAnchor.constraint(equalTo: cornerLabel.bottomAnchor, constant: 22),
            underTitle.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            arcLabel.topAnchor.constraint(equalTo: underTitle.bottomAnchor, constant: 10),
            arcLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 36),
            arcLabelsField.centerYAnchor.constraint(equalTo: arcLabel.centerYAnchor),
            arcLabelsField.leadingAnchor.constraint(equalTo: treeLabel.trailingAnchor, constant: 8),
            arcLabelsField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            treeLabel.topAnchor.constraint(equalTo: arcLabel.bottomAnchor, constant: 12),
            treeLabel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 36),
            treeLabelsField.centerYAnchor.constraint(equalTo: treeLabel.centerYAnchor),
            treeLabelsField.leadingAnchor.constraint(equalTo: arcLabelsField.leadingAnchor),
            treeLabelsField.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            hint.topAnchor.constraint(equalTo: treeLabel.bottomAnchor, constant: 8),
            hint.leadingAnchor.constraint(equalTo: arcLabel.leadingAnchor),
            hint.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),

            colorsTitle.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 20),
            colorsTitle.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            colorStack.topAnchor.constraint(equalTo: colorsTitle.bottomAnchor, constant: 8),
            colorStack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 36),
            defaultsButton.centerYAnchor.constraint(equalTo: colorWells[0].centerYAnchor),
            defaultsButton.leadingAnchor.constraint(equalTo: colorStack.trailingAnchor, constant: 16),
            colorHint.topAnchor.constraint(equalTo: colorStack.bottomAnchor, constant: 8),
            colorHint.leadingAnchor.constraint(equalTo: colorStack.leadingAnchor),
            colorHint.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
        ])

        update()
        // A form: nothing here can use extra room, so it stays centered.
        view = SettingsLayout.centeredRoot(around: root, width: 460)
        preferredContentSize = NSSize(width: 460, height: 408)
    }

    /// The controls from the settings.
    private func update() {
        let settings = AppSettings.shared
        opensOnControl.selectedSegment = settings.extendedContextOpensOn.rawValue
        arcStyleControl.selectedSegment = ArcStyle.allCases.firstIndex(of: settings.arcStyle) ?? 0
        cornerSlider.doubleValue = settings.arcCornerRadius
        updateCorner()
        arcLabelsField.stringValue = settings.arcWordLabels.joined(separator: ", ")
        treeLabelsField.stringValue = settings.treeNodeLabels.joined(separator: ", ")
        let colours = [settings.treeWordColor, settings.treeLabelColor, settings.treeRelationColor, settings.treeEdgeColor,
                       settings.treeNodeColor]
        for (well, colour) in zip(colorWells, colours) { well.color = colour }
    }

    @objc private func opensOnChanged() {
        AppSettings.shared.extendedContextOpensOn = ExtendedContextDisplay(rawValue: opensOnControl.selectedSegment) ?? .text
    }

    @objc private func arcStyleChanged() {
        AppSettings.shared.arcStyle = ArcStyle.allCases[max(arcStyleControl.selectedSegment, 0)]
        updateCorner()
    }

    @objc private func cornerRadiusChanged() {
        AppSettings.shared.arcCornerRadius = cornerSlider.doubleValue.rounded()
        updateCorner()
    }

    /// The radius in points; the slider only for the styles with corners.
    private func updateCorner() {
        cornerValueLabel.stringValue = "\(Int(cornerSlider.doubleValue.rounded())) pt"
        cornerSlider.isEnabled = AppSettings.shared.arcStyle != .round
    }

    @objc private func colorChanged(_ sender: NSColorWell) {
        let settings = AppSettings.shared
        switch colorWells.firstIndex(of: sender) {
        case 0: settings.treeWordColor = sender.color
        case 1: settings.treeLabelColor = sender.color
        case 2: settings.treeRelationColor = sender.color
        case 3: settings.treeEdgeColor = sender.color
        case 4: settings.treeNodeColor = sender.color
        default: break
        }
    }

    @objc private func resetColors() {
        AppSettings.shared.resetTreeColors()
        update()
    }

    /// The attribute lists, when a field is left (split as the query editor's exceptions are).
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let attributes = CQLValues.exceptions(from: field.stringValue)
        if field === arcLabelsField {
            AppSettings.shared.arcWordLabels = attributes
        } else if field === treeLabelsField {
            AppSettings.shared.treeNodeLabels = attributes
        }
        field.stringValue = attributes.joined(separator: ", ")
    }
}
