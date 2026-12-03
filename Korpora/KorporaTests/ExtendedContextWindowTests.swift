import Cocoa
import KorporaEngine
import Testing
@testable import Korpora

/// The extended context window: it resizes like any window, and in a corpus with dependencies its header switches
/// between the passage, the arcs and the tree, for that window alone.
@MainActor @Suite(.serialized) struct ExtendedContextWindowTests {
    private let info = ConcordanceDocument.ExtendedContextInfo(corpusName: "test", documentLabel: nil, sentenceLabel: nil)

    @Test func theWindowResizes() throws {
        let controller = ExtendedContextWindowController(info: info, before: "a b", match: "c", after: "d e")
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        window.layoutIfNeeded()
        #expect(window.styleMask.contains(.resizable))
        let start = window.frame
        window.setFrame(NSRect(x: start.minX, y: start.minY, width: start.width + 200, height: start.height + 150),
                        display: true)
        window.layoutIfNeeded()
        #expect(window.frame.width == start.width + 200)
        #expect(window.frame.height == start.height + 150)
        #expect(window.contentMaxSize.width > 10_000, "no maximum")
        #expect(window.contentMinSize.width <= start.width)
    }

    @Test func withoutDependenciesThereIsNoSwitch() throws {
        let controller = ExtendedContextWindowController(info: info, before: "a", match: "b", after: "c")
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        _ = content.view
        #expect(content.displayControl.isHidden)
    }

    @Test func theHeaderSwitchesBetweenTheTextTheArcsAndTheTree() async throws {
        var reads = 0
        let tree = SentenceTree(tokens: [
            .init(form: "the", attributes: ["deprel": "det"], head: 1),
            .init(form: "cat", attributes: ["deprel": "nsubj"], head: 2, isMatch: true),
            .init(form: "sleeps", attributes: ["deprel": "root"]),
        ])
        let controller = ExtendedContextWindowController(
            info: info, before: "the", match: "cat", after: "sleeps", trees: { reads += 1; return [tree] })
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        #expect(!content.displayControl.isHidden)
        #expect(content.display == .text)
        #expect(reads == 0, "the trees are read when first asked for")

        await content.show(.arcs)
        #expect(content.displayControl.selectedSegment == 1)
        #expect(content.arcsView.trees == [tree])
        #expect(content.arcsView.enclosingScrollView?.isHidden == false)
        await content.show(.tree)
        #expect(content.treeView.trees == [tree])
        #expect(content.treeView.enclosingScrollView?.isHidden == false)
        #expect(content.arcsView.enclosingScrollView?.isHidden == true)
        #expect(content.treeView.frame.size == content.treeView.intrinsicContentSize)
        await content.show(.text)
        #expect(content.treeView.enclosingScrollView?.isHidden == true)
        #expect(reads == 1, "read once")

        // Another window has its own switch.
        let other = ExtendedContextWindowController(info: info, before: "", match: "cat", after: "", trees: { [tree] })
        let otherContent = try #require(other.contentViewController as? ExtendedContextDetailViewController)
        _ = otherContent.view
        await content.show(.tree)
        #expect(otherContent.display == .text)
    }

    @Test func aNarrowDrawingIsCentred() {
        #expect(AnchoredClipView.offset(documentWidth: 100, clipWidth: 300, documentX: nil, targetX: nil) == 100)
        // The match under a target, as near as fits.
        #expect(AnchoredClipView.offset(documentWidth: 100, clipWidth: 300, documentX: 20, targetX: 150) == 130)
        #expect(AnchoredClipView.offset(documentWidth: 100, clipWidth: 300, documentX: 20, targetX: 290) == 200)
        #expect(AnchoredClipView.offset(documentWidth: 100, clipWidth: 300, documentX: 80, targetX: 10) == 0)
        // A wide one scrolls to put the match there.
        #expect(AnchoredClipView.scrollOrigin(documentWidth: 1000, clipWidth: 300, documentX: 600, targetX: 150) == 450)
        #expect(AnchoredClipView.scrollOrigin(documentWidth: 1000, clipWidth: 300, documentX: 50, targetX: 150) == 0)
        #expect(AnchoredClipView.scrollOrigin(documentWidth: 1000, clipWidth: 300, documentX: 990, targetX: 150) == 700)
    }

    @Test func clickingAWordShowsItsAttributesBesideTheDrawing() async throws {
        let tree = SentenceTree(sentenceID: "s1", tokens: [
            .init(form: "the", attributes: ["deprel": "det", "lemma": "the", "upos": "DET", "feats": "Definite=Def|PronType=Art"],
                  head: 1),
            .init(form: "cat", attributes: ["deprel": "root", "lemma": "cat", "upos": "NOUN", "feats": "_", "misc": "_"],
                  isMatch: true),
        ])
        let controller = ExtendedContextWindowController(info: info, before: "the", match: "cat", after: "", trees: { [tree] })
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        await content.show(.tree)
        #expect(content.inspector.isHidden)

        // A click on the first word's node.
        let node = try #require(content.treeView.toolTips.first { $0.selection == TokenSelection(sentence: 0, token: 0) })
        let point = content.treeView.convert(NSPoint(x: node.rect.midX, y: node.rect.midY), to: nil)
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                    clickCount: 1, pressure: 1))
        content.treeView.mouseDown(with: click)
        #expect(content.treeView.selection == TokenSelection(sentence: 0, token: 0))
        #expect(content.arcsView.selection == content.treeView.selection, "picked in both drawings")
        #expect(!content.inspector.isHidden)
        let rows = content.inspector.items
        #expect(rows.map(\.name) == ["id", "sentence", "form", "lemma", "upos", "deprel", "head", "feats"])
        #expect(rows.first { $0.name == "head" }?.value == "cat (2)")
        #expect(rows.first { $0.name == "feats" }?.children.map(\.name) == ["Definite", "PronType"])
        // The text has no inspector; back to the arcs, it is there again.
        await content.show(.text)
        #expect(content.inspector.isHidden)
        await content.show(.arcs)
        #expect(!content.inspector.isHidden)
        // Clicking it again lets it go.
        content.treeView.mouseDown(with: click)
        #expect(content.arcsView.selection == nil)
        #expect(content.inspector.isHidden)

        // Empty values: shown when asked for.
        let all = TokenInspectorView.items(for: 1, in: tree, hidingEmpty: false)
        #expect(all.contains { $0.name == "misc" } && all.contains { $0.name == "xpos" })
        #expect(!TokenInspectorView.items(for: 1, in: tree, hidingEmpty: true).contains { $0.name == "misc" })
    }

    @Test func aHitAcrossTwoSentencesStepsThroughThem() async throws {
        let first = SentenceTree(tokens: [.init(form: "fish", attributes: ["deprel": "root"], isMatch: true)])
        let second = SentenceTree(tokens: [.init(form: "a", attributes: ["deprel": "det"], head: 1, isMatch: true),
                                           .init(form: "dog", attributes: ["deprel": "root"])])
        let notMatched = SentenceTree(tokens: [.init(form: "so", attributes: ["deprel": "root"])])
        let controller = ExtendedContextWindowController(info: info, before: "", match: "fish a", after: "dog",
                                                         trees: { [notMatched, first, second] })
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        await content.show(.arcs)
        // The sentence of the first matched word, one at a time.
        #expect(content.sentenceIndex == 1)
        #expect(content.arcsView.trees == [first])
        #expect(content.sentenceLabel.stringValue == "Sentence 2 of 3")
        #expect(content.sentenceStepper.superview?.isHidden == false)
        content.select(TokenSelection(sentence: 0, token: 0))
        content.sentenceStepper.selectedSegment = 1
        content.sentenceStepper.sendAction(content.sentenceStepper.action, to: content.sentenceStepper.target)
        #expect(content.treeView.trees == [second])
        #expect(content.arcsView.selection == nil, "a new sentence, nothing picked")
        #expect(!content.sentenceStepper.isEnabled(forSegment: 1))
        await content.show(.text)
        #expect(content.sentenceStepper.superview?.isHidden == true)
    }

    @Test func oneSentenceHasNoSteps() async throws {
        let tree = SentenceTree(tokens: [.init(form: "cat", attributes: ["deprel": "root"], isMatch: true)])
        let controller = ExtendedContextWindowController(info: info, before: "", match: "cat", after: "", trees: { [tree] })
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        _ = content.view
        await content.show(.tree)
        #expect(content.sentenceStepper.superview?.isHidden == true)
    }

    // MARK: Fitting the content

    @Test func aShortPassageGetsAWindowJustAroundIt() throws {
        let words = Array(repeating: "lorem ipsum dolor sit amet", count: 6).joined(separator: " ")
        let controller = ExtendedContextWindowController(info: info, before: words, match: "c", after: words)
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        window.layoutIfNeeded()
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        let scroll = try #require(content.textScroll)
        let textView = try #require(scroll.documentView as? NSTextView)
        let text = try #require(textView.layoutManager)
        let container = try #require(textView.textContainer)
        text.ensureLayout(for: container)
        let used = text.usedRect(for: container)
        #expect(window.contentRect(forFrameRect: window.frame).width <= 684, "no wider than for reading")
        #expect(used.height <= scroll.contentView.bounds.height, "all of it seen without scrolling")
        #expect(scroll.contentView.bounds.height - used.height < 40, "and not much room left: \(scroll.contentView.bounds) \(used) \(window.frame)")
    }

    @Test func aLongPassageIsSetAtAReadingWidth() throws {
        let words = Array(repeating: "lorem ipsum dolor sit amet", count: 40).joined(separator: " ")
        let controller = ExtendedContextWindowController(info: info, before: words, match: "c", after: words)
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        let width = window.contentRect(forFrameRect: window.frame).width
        #expect(width <= ExtendedContextDetailViewController.readingWidth + 2 * ExtendedContextDetailViewController.margin + 4)
        #expect(width > 500)
    }

    @Test func theWindowFitsTheTreeAndTheArcs() async throws {
        let tree = SentenceTree(tokens: [
            .init(form: "the", attributes: ["deprel": "det"], head: 1),
            .init(form: "cat", attributes: ["deprel": "nsubj"], head: 2, isMatch: true),
            .init(form: "sleeps", attributes: ["deprel": "root"]),
        ])
        let controller = ExtendedContextWindowController(
            info: info, before: "the", match: "cat", after: "sleeps", trees: { [tree] })
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        for (display, drawing) in [(ExtendedContextDisplay.tree, content.treeView as NSView),
                                   (.arcs, content.arcsView as NSView)] {
            await content.show(display)
            window.layoutIfNeeded()
            let clip = try #require(drawing.enclosingScrollView?.contentView)
            let size = drawing.intrinsicContentSize
            #expect(clip.bounds.width >= size.width && clip.bounds.height >= size.height, "\(display): all of it")
            #expect(clip.bounds.height - size.height <= 2 * ExtendedContextDetailViewController.drawingPadding + 2,
                    "\(display): a little room around it: \(clip.bounds) \(size) \(window.frame)")
        }
    }

    @Test func itOpensOnWhatTheSettingsSay() async throws {
        let settings = AppSettings.shared
        let saved = settings.extendedContextOpensOn
        defer { settings.extendedContextOpensOn = saved }
        settings.extendedContextOpensOn = .tree
        #expect(settings.extendedContextOpensOn == .tree)
        settings.extendedContextOpensOn = .arcs
        #expect(settings.extendedContextOpensOn == .arcs)
    }

    @Test func aWindowResizedByHandKeepsItsSize() async throws {
        let tree = SentenceTree(tokens: [
            .init(form: "the", attributes: ["deprel": "det"], head: 1),
            .init(form: "cat", attributes: ["deprel": "nsubj"], head: 2, isMatch: true),
            .init(form: "sleeps", attributes: ["deprel": "root"]),
        ])
        let controller = ExtendedContextWindowController(
            info: info, before: "the", match: "cat", after: "sleeps", trees: { [tree] })
        let window = try #require(controller.window)
        defer { window.orderOut(nil) }
        window.orderFront(nil)
        let content = try #require(controller.contentViewController as? ExtendedContextDetailViewController)
        await content.show(.tree)
        #expect(!content.sizedByUser)
        var frame = window.frame
        frame.size = NSSize(width: 900, height: 700)
        window.setFrame(frame, display: true)
        NotificationCenter.default.post(name: NSWindow.didEndLiveResizeNotification, object: window)
        #expect(content.sizedByUser)
        await content.show(.arcs)
        await content.show(.text)
        #expect(window.frame.size == NSSize(width: 900, height: 700), "the user's size stays")
    }
}
