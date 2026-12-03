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
        #expect(window.contentMinSize.width < start.width)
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
}
