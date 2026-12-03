import Cocoa
import KorporaEngine
import Testing
@testable import Korpora

/// Step 4 of docs/trees.md: the drawings as PDF, PNG and SVG; the extended context window's Export formats; the tree's
/// sentence above it, linked by hovering and clicking.
@MainActor @Suite(.serialized) struct TreeExportTests {
    private let tree = SentenceTree(sentenceID: "s1", tokens: [
        .init(form: "the", attributes: ["deprel": "det", "upos": "DET"], head: 1),
        .init(form: "cat", attributes: ["deprel": "nsubj", "upos": "NOUN"], head: 2, isMatch: true),
        .init(form: "sleeps", attributes: ["deprel": "root", "upos": "VERB"]),
        .init(form: "<&>", attributes: ["deprel": "punct", "upos": "PUNCT"], head: 2),
    ])
    private let info = ConcordanceDocument.ExtendedContextInfo(corpusName: "test", documentLabel: nil, sentenceLabel: nil)

    private func drawings() -> [any TreeDrawing] {
        let arcs = SentenceArcsView()
        arcs.trees = [tree]
        let tree = SentenceTreeView()
        tree.trees = [self.tree]
        for drawing in [arcs, tree] as [any TreeDrawing] { drawing.setFrameSize(drawing.intrinsicContentSize) }
        return [arcs, tree]
    }

    @Test func svgHasEveryWordAsTextAndTheLinesAsPaths() throws {
        for style in ArcStyle.allCases {
            let settings = AppSettings.shared
            let saved = settings.arcStyle
            defer { settings.arcStyle = saved }
            settings.arcStyle = style
            for drawing in drawings() {
                let svg = TreeDrawingExport.svg(drawing, title: "A & B", description: ["Corpus: test"])
                #expect(svg.hasPrefix("<?xml"))
                #expect(svg.contains("width=\"\(SVGTreeCanvas.number(drawing.bounds.width))\""))
                #expect(svg.contains("<title>A &amp; B</title>") && svg.contains("<desc>Corpus: test</desc>"))
                for word in ["the", "cat", "sleeps", "&lt;&amp;&gt;"] { #expect(svg.contains(">\(word)</tspan>"), "\(word)") }
                #expect(!svg.contains("<&>"), "escaped")
                #expect(svg.contains("font-weight=\"bold\""), "the matched word")
                #expect(svg.components(separatedBy: "<path").count > 4)
                if drawing is SentenceArcsView {
                    #expect(svg.contains(">nsubj</tspan>") && svg.contains("clip-path=\"url(#gap1)\""), "the labels' gaps")
                }
                // It parses.
                let parsed = try XMLDocument(xmlString: svg)
                #expect(parsed.rootElement()?.name == "svg")
            }
        }
    }

    @Test func numbersAndColoursInSVG() {
        #expect(SVGTreeCanvas.number(12) == "12")
        #expect(SVGTreeCanvas.number(12.345) == "12.35")
        #expect(SVGTreeCanvas.number(-0.5) == "-0.5")
        #expect(SVGTreeCanvas.paint("fill", NSColor(srgbRed: 1, green: 0, blue: 0.5, alpha: 1)) == "fill=\"#ff0080\"")
        #expect(SVGTreeCanvas.paint("stroke", NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.25))
                == "stroke=\"#000000\" stroke-opacity=\"0.25\"")
    }

    @Test func pdfAndPNG() throws {
        for drawing in drawings() {
            let pdf = TreeDrawingExport.pdf(drawing)
            #expect(pdf.starts(with: Data("%PDF".utf8)))
            let png = try #require(TreeDrawingExport.png(drawing))
            let image = try #require(NSBitmapImageRep(data: png))
            #expect(image.pixelsWide == Int(ceil(drawing.bounds.width * 2)))
            #expect(image.pixelsHigh == Int(ceil(drawing.bounds.height * 2)))
            // On white, with something drawn.
            #expect(image.colorAt(x: 1, y: 1)?.usingColorSpace(.sRGB)?.redComponent ?? 0 > 0.99)
            let dark = (0..<image.pixelsHigh).contains { y in
                (0..<image.pixelsWide).contains { x in (image.colorAt(x: x, y: y)?.brightnessComponent ?? 1) < 0.5 }
            }
            #expect(dark)
        }
    }

    @Test func theWindowExportsTheDrawingShowing() async throws {
        let controller = ExtendedContextWindowController(info: info, before: "the", match: "cat", after: "sleeps",
                                                         trees: { [tree] })
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        _ = content.view
        #expect(content.drawingCopy() == nil, "the text has no drawing")
        await content.show(.tree)
        let copy = try #require(content.drawingCopy() as? SentenceTreeView)
        #expect(!copy.showsSentence && copy.selection == nil, "a copy for a file: no sentence strip, nothing picked")
        #expect(content.treeView.showsSentence)
        await content.show(.arcs)
        #expect(content.drawingCopy() is SentenceArcsView)
        #expect(ExportFormatOption.drawing == [.pdf, .png, .svg])
    }

    @Test func theSourceStandsAboveTheDrawingInThePicture() throws {
        let source = [AnalysisSource.Line(label: "Corpus", value: "UD Czech"), .init(label: "Query", value: "[lemma=\"kocour\"]")]
        for drawing in drawings() {
            let sourced = SourcedTreeDrawing(drawing, source: source)
            #expect(sourced.bounds.height > drawing.bounds.height + 2 * 12, "two lines and an empty one above it")
            #expect(sourced.bounds.width >= drawing.bounds.width)
            let svg = TreeDrawingExport.svg(sourced, title: "t")
            #expect(svg.contains(">Corpus: UD Czech</tspan>") && svg.contains(">Query: [lemma=&quot;kocour&quot;]</tspan>"))
            #expect(svg.contains("text-anchor=\"start\"") && svg.contains("<g transform=\"translate(0 "))
            _ = try XMLDocument(xmlString: svg)
            let png = try #require(TreeDrawingExport.png(sourced))
            #expect(NSBitmapImageRep(data: png)?.pixelsHigh == Int(ceil(sourced.bounds.height * 2)))
            #expect(TreeDrawingExport.pdf(sourced).starts(with: Data("%PDF".utf8)))
        }
        // A long line widens the picture.
        let long = SourcedTreeDrawing(drawings()[1], source: [.init(label: "Query", value: String(repeating: "x", count: 300))])
        #expect(long.bounds.width > drawings()[1].bounds.width)
    }

    // MARK: The sentence above the tree

    private func treeInWindow() async throws -> (ExtendedContextWindowController, ExtendedContextDetailViewController) {
        let controller = ExtendedContextWindowController(info: info, before: "the", match: "cat", after: "sleeps",
                                                         trees: { [tree] })
        let window = try #require(controller.window)
        window.orderFront(nil)
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        await content.show(.tree)
        return (controller, content)
    }

    @Test func theSentenceStandsAboveTheTree() async throws {
        let (controller, content) = try await treeInWindow()
        defer { controller.window?.orderOut(nil) }
        let view = content.treeView
        var last: CGFloat = -1
        for token in tree.tokens.indices {
            let rects = try #require(view.rects(of: TokenSelection(sentence: 0, token: token)))
            let word = try #require(rects.sentence)
            #expect(word.maxY < rects.node.minY, "above the tree")
            #expect(word.minX > last, "in the sentence's order")
            last = word.maxX
        }
        // No space where the corpus has none.
        var joined = tree
        joined.tokens[2].attributes["misc"] = "SpaceAfter=No"
        let tight = SentenceTreeView()
        tight.showsSentence = true
        tight.trees = [joined]
        let sleeps = try #require(tight.rects(of: TokenSelection(sentence: 0, token: 2))?.sentence)
        let mark = try #require(tight.rects(of: TokenSelection(sentence: 0, token: 3))?.sentence)
        #expect(mark.minX - sleeps.maxX < 1)
        let plain = SentenceTreeView()
        plain.trees = [tree]
        #expect(plain.rects(of: TokenSelection(sentence: 0, token: 0))?.sentence == nil)
        #expect(plain.intrinsicContentSize.height < view.intrinsicContentSize.height)
    }

    @Test func hoveringAWordOrANodeMarksBoth() async throws {
        let (controller, content) = try await treeInWindow()
        defer { controller.window?.orderOut(nil) }
        let view = content.treeView
        let cat = TokenSelection(sentence: 0, token: 1)
        let rects = try #require(view.rects(of: cat))
        view.hover(at: NSPoint(x: rects.sentence!.midX, y: rects.sentence!.midY))
        #expect(view.hovered == cat)
        view.hover(at: NSPoint(x: rects.node.midX, y: rects.node.midY))
        #expect(view.hovered == cat)
        view.hover(at: NSPoint(x: 1, y: view.bounds.maxY - 1))
        #expect(view.hovered == nil)
    }

    @Test func clickingAWordInTheSentencePicksAndRingsItsNode() async throws {
        let (controller, content) = try await treeInWindow()
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        let view = content.treeView
        let sleeps = TokenSelection(sentence: 0, token: 2)
        let word = try #require(view.rects(of: sleeps)?.sentence)
        let point = view.convert(NSPoint(x: word.midX, y: word.midY), to: nil)
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                    clickCount: 1, pressure: 1))
        view.mouseDown(with: click)
        #expect(view.selection == sleeps)
        #expect(!content.inspector.isHidden, "the inspector shows it")
        #expect(view.pulse?.selection == sleeps)
        // Clicking it again keeps it picked (a word in the sentence only ever picks), and rings it again. (The window
        // has grown for the inspector: the word is elsewhere in it now.)
        let again = view.convert(NSPoint(x: word.midX, y: word.midY), to: nil)
        view.mouseDown(with: try #require(NSEvent.mouseEvent(
            with: .leftMouseDown, location: again, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        #expect(view.selection == sleeps)
        try await Task.sleep(for: .seconds(SentenceTreeView.pulseDuration + 0.3))
        #expect(view.pulse == nil, "the ring is gone")
    }
}

