import AppKit

/// A clip view that holds one point of its document view at one point of itself, horizontally: `documentX` (nil: the
/// document's middle) at `targetX` (nil: the clip's middle). A document narrower than the clip stands there, as near
/// as fits; a wider one scrolls as usual and starts there (`scrollToAnchor`). Vertically nothing changes.
///
/// Under an expanded concordance line it centres the tree under the Match column; in the extended context window it
/// centres a tree narrower than the window.
final class AnchoredClipView: NSClipView {
    var documentX: CGFloat? { didSet { needsLayout = true } }
    var targetX: CGFloat? { didSet { needsLayout = true } }
    /// For a document wider than the clip, the point to start scrolled to under `targetX`, when not `documentX`
    /// (the concordance centres a short tree, but starts a long one at its hit).
    var wideDocumentX: CGFloat?

    /// Where the document's left edge stands in the clip, for a document narrower than the clip.
    static func offset(documentWidth: CGFloat, clipWidth: CGFloat, documentX: CGFloat?, targetX: CGFloat?) -> CGFloat {
        let wanted = (targetX ?? clipWidth / 2) - (documentX ?? documentWidth / 2)
        return min(max(wanted, 0), max(clipWidth - documentWidth, 0))
    }

    /// Where the clip's bounds start, for a document wider than the clip: the anchor as near the target as scrolling
    /// allows.
    static func scrollOrigin(documentWidth: CGFloat, clipWidth: CGFloat, documentX: CGFloat?, targetX: CGFloat?) -> CGFloat {
        let wanted = (documentX ?? documentWidth / 2) - (targetX ?? clipWidth / 2)
        return min(max(wanted, 0), max(documentWidth - clipWidth, 0))
    }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let document = documentView else { return rect }
        let width = document.frame.width
        if width < rect.width {
            rect.origin.x = -Self.offset(documentWidth: width, clipWidth: rect.width, documentX: documentX, targetX: targetX)
        }
        return rect
    }

    /// Scrolls so the anchor is where it should be (a wider document's starting place; a narrower one's place).
    func scrollToAnchor() {
        guard let document = documentView else { return }
        let width = document.frame.width
        var origin = bounds.origin
        origin.x = width < bounds.width
            ? -Self.offset(documentWidth: width, clipWidth: bounds.width, documentX: documentX, targetX: targetX)
            : Self.scrollOrigin(documentWidth: width, clipWidth: bounds.width, documentX: wideDocumentX ?? documentX,
                                targetX: targetX)
        scroll(to: origin)
        (superview as? NSScrollView)?.reflectScrolledClipView(self)
    }

    override func layout() {
        super.layout()
        // A resize keeps a narrow document at its place.
        if let width = documentView?.frame.width, width < bounds.width { scrollToAnchor() }
    }
}
