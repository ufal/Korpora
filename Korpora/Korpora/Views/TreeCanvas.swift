import AppKit

/// What the dependency drawings (`SentenceArcsView`, `SentenceTreeView`) draw on (docs/trees.md, step 4): the screen,
/// a PDF or an image through AppKit (`AppKitTreeCanvas`), or SVG (`SVGTreeCanvas`). The drawings are flipped (y grows
/// down), as SVG is.
@MainActor
protocol TreeCanvas: AnyObject {
    func stroke(_ path: NSBezierPath, colour: NSColor, width: CGFloat)
    /// Strokes `path` except inside `gap` (an arc's label sits in a gap of its line).
    func stroke(_ path: NSBezierPath, colour: NSColor, width: CGFloat, outside gap: NSRect)
    func fill(_ path: NSBezierPath, colour: NSColor)
    /// `text` on one line, its top left at `point` (in SVG centred on where AppKit centres it).
    func draw(_ text: NSAttributedString, at point: NSPoint)
    /// `text` on one line from `point` (its top left) on, left-aligned in SVG too: a line that is not under anything.
    func drawLeft(_ text: NSAttributedString, at point: NSPoint)
    /// Draws what `body` draws moved by `offset`.
    func translated(by offset: NSPoint, _ body: () -> Void)
}

/// A drawing that can draw itself on any canvas: exported as PDF, PNG or SVG (`TreeDrawingExport`).
@MainActor
protocol TreeDrawing: NSView {
    func render(on canvas: TreeCanvas)
}

/// The current AppKit graphics context: the view on screen, a PDF, a bitmap, a printed page.
final class AppKitTreeCanvas: TreeCanvas {
    func stroke(_ path: NSBezierPath, colour: NSColor, width: CGFloat) {
        colour.setStroke()
        path.lineWidth = width
        path.stroke()
    }

    func stroke(_ path: NSBezierPath, colour: NSColor, width: CGFloat, outside gap: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        // Everything but the gap (even-odd).
        let clip = NSBezierPath(rect: gap.insetBy(dx: -100_000, dy: -100_000))
        clip.append(NSBezierPath(rect: gap))
        clip.windingRule = .evenOdd
        clip.addClip()
        stroke(path, colour: colour, width: width)
        NSGraphicsContext.restoreGraphicsState()
    }

    func fill(_ path: NSBezierPath, colour: NSColor) {
        colour.setFill()
        path.fill()
    }

    func draw(_ text: NSAttributedString, at point: NSPoint) {
        text.draw(at: point)
    }

    func drawLeft(_ text: NSAttributedString, at point: NSPoint) {
        text.draw(at: point)
    }

    func translated(by offset: NSPoint, _ body: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let move = NSAffineTransform()
        move.translateX(by: offset.x, yBy: offset.y)
        move.concat()
        body()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// Records the drawing as SVG elements. Colours are resolved as they are drawn (the caller picks the appearance);
/// text stays text, centred on where AppKit would have centred it, so a renderer with other font metrics keeps the
/// words under their arcs and nodes.
final class SVGTreeCanvas: TreeCanvas {
    private(set) var elements: [String] = []
    private var clips = 0

    func stroke(_ path: NSBezierPath, colour: NSColor, width: CGFloat) {
        elements.append("<path d=\"\(Self.data(of: path))\" fill=\"none\" \(Self.paint("stroke", colour)) "
                        + "stroke-width=\"\(Self.number(width))\"/>")
    }

    func stroke(_ path: NSBezierPath, colour: NSColor, width: CGFloat, outside gap: NSRect) {
        clips += 1
        let outer = gap.insetBy(dx: -100_000, dy: -100_000)
        let id = "gap\(clips)"
        elements.append("<clipPath id=\"\(id)\"><path clip-rule=\"evenodd\" d=\"\(Self.rectangle(outer)) "
                        + "\(Self.rectangle(gap))\"/></clipPath>")
        elements.append("<path d=\"\(Self.data(of: path))\" fill=\"none\" \(Self.paint("stroke", colour)) "
                        + "stroke-width=\"\(Self.number(width))\" clip-path=\"url(#\(id))\"/>")
    }

    func fill(_ path: NSBezierPath, colour: NSColor) {
        elements.append("<path d=\"\(Self.data(of: path))\" \(Self.paint("fill", colour))/>")
    }

    func draw(_ text: NSAttributedString, at point: NSPoint) {
        write(text, at: point, centred: true)
    }

    func drawLeft(_ text: NSAttributedString, at point: NSPoint) {
        write(text, at: point, centred: false)
    }

    func translated(by offset: NSPoint, _ body: () -> Void) {
        elements.append("<g transform=\"translate(\(Self.number(offset.x)) \(Self.number(offset.y)))\">")
        body()
        elements.append("</g>")
    }

    private func write(_ text: NSAttributedString, at point: NSPoint, centred: Bool) {
        guard text.length > 0 else { return }
        let size = text.size()
        let first = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: NSFont.systemFontSize)
        let baseline = point.y + first.ascender
        var spans = ""
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            let font = attributes[.font] as? NSFont ?? first
            let colour = attributes[.foregroundColor] as? NSColor ?? .labelColor
            let traits = font.fontDescriptor.symbolicTraits
            var style = "font-family=\"\(Self.escaped(Self.family(of: font)))\" font-size=\"\(Self.number(font.pointSize))\""
            if traits.contains(.bold) { style += " font-weight=\"bold\"" }
            if traits.contains(.italic) { style += " font-style=\"italic\"" }
            let string = (text.string as NSString).substring(with: range)
            spans += "<tspan \(style) \(Self.paint("fill", colour))>\(Self.escaped(string))</tspan>"
        }
        let x = centred ? point.x + size.width / 2 : point.x
        elements.append("<text x=\"\(Self.number(x))\" y=\"\(Self.number(baseline))\" "
                        + "text-anchor=\"\(centred ? "middle" : "start")\" xml:space=\"preserve\">\(spans)</text>")
    }

    /// The whole document, `size` points, with a title and a description (where it comes from).
    func document(size: NSSize, title: String, description: [String] = []) -> String {
        var lines = ["<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
                     "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\(Self.number(size.width))\" "
                         + "height=\"\(Self.number(size.height))\" viewBox=\"0 0 \(Self.number(size.width)) "
                         + "\(Self.number(size.height))\">",
                     "<title>\(Self.escaped(title))</title>"]
        if !description.isEmpty { lines.append("<desc>\(Self.escaped(description.joined(separator: "\n")))</desc>") }
        lines += elements
        lines.append("</svg>")
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Writing SVG

    /// A path's `d`: its moves, lines, curves and closes.
    static func data(of path: NSBezierPath) -> String {
        var parts: [String] = []
        var points = [NSPoint](repeating: .zero, count: 3)
        for index in 0..<path.elementCount {
            switch path.element(at: index, associatedPoints: &points) {
            case .moveTo: parts.append("M\(pair(points[0]))")
            case .lineTo: parts.append("L\(pair(points[0]))")
            case .cubicCurveTo: parts.append("C\(pair(points[0])) \(pair(points[1])) \(pair(points[2]))")
            case .quadraticCurveTo: parts.append("Q\(pair(points[0])) \(pair(points[1]))")
            case .closePath: parts.append("Z")
            @unknown default: break
            }
        }
        return parts.joined(separator: " ")
    }

    private static func rectangle(_ rect: NSRect) -> String {
        "M\(pair(rect.origin)) H\(number(rect.maxX)) V\(number(rect.maxY)) H\(number(rect.minX)) Z"
    }

    private static func pair(_ point: NSPoint) -> String { "\(number(point.x)) \(number(point.y))" }

    /// At most two decimals, no trailing zeros.
    static func number(_ value: CGFloat) -> String {
        let rounded = (value * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%g", rounded)
    }

    /// `fill="#rrggbb"` or `stroke=…`, and its opacity when not opaque.
    static func paint(_ property: String, _ colour: NSColor) -> String {
        guard let rgb = colour.usingColorSpace(.sRGB) else { return "\(property)=\"#000000\"" }
        let hex = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
            .map { String(format: "%02x", Int(($0 * 255).rounded().clamped(0, 255))) }.joined()
        let alpha = rgb.alphaComponent
        return "\(property)=\"#\(hex)\"" + (alpha < 0.999 ? " \(property)-opacity=\"\(number(alpha))\"" : "")
    }

    /// The font's family for a renderer that may not have it: the system font by its names elsewhere too.
    private static func family(of font: NSFont) -> String {
        let name = font.familyName ?? ""
        if name.isEmpty || name.hasPrefix(".") {
            return "-apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Helvetica Neue', Helvetica, Arial, sans-serif"
        }
        return "'\(name)', sans-serif"
    }

    static func escaped(_ string: String) -> String {
        string.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

private extension CGFloat {
    func clamped(_ low: CGFloat, _ high: CGFloat) -> CGFloat { Swift.min(Swift.max(self, low), high) }
}

/// A drawing with where it comes from above it (Export's "Include source information"), laid out as the extended
/// context window's header shows it (`AnalysisSourceHeaderView`): each line 11 pt in the header's grey, 2 pt apart,
/// left-aligned with the drawing, 10 pt above the drawing's own frame.
final class SourcedTreeDrawing: NSView, TreeDrawing {
    let drawing: any TreeDrawing
    private let lines: [NSAttributedString]
    /// The drawing's own margin (`SentenceArcsView.margin`, `SentenceTreeView.margin`), which the lines line up with.
    private static let margin: CGFloat = 10
    /// As the window's header: the font, the lines' spacing, the gap under them.
    static let font = NSFont.systemFont(ofSize: 11)
    /// The header's grey as it looks: a label in the secondary label colour (black at 50%) draws as dark as an opaque
    /// grey of 0.32 on white (measured, 2026-12-03), darker than the same colour in drawn text (0.5), so a picture
    /// would look paler than the window. Fixed: the picture is always light.
    static let colour = NSColor(srgbRed: 0.32, green: 0.32, blue: 0.32, alpha: 1)
    private static let lineSpacing: CGFloat = 2
    private static let gap: CGFloat = 10
    /// A line's height (a label's, as in the header), and where the drawing starts.
    private let lineHeight: CGFloat
    private let drawingTop: CGFloat

    override var isFlipped: Bool { true }

    init(_ drawing: any TreeDrawing, source: [AnalysisSource.Line]) {
        self.drawing = drawing
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: Self.colour]
        lines = source.map { NSAttributedString(string: $0.text, attributes: attributes) }
        let label = NSTextField(labelWithString: "Corpus")
        label.font = Self.font
        lineHeight = ceil(label.fittingSize.height)
        let block = CGFloat(lines.count) * lineHeight + CGFloat(max(lines.count - 1, 0)) * Self.lineSpacing
        drawingTop = lines.isEmpty ? 0 : Self.margin + block + Self.gap
        let width = max(drawing.bounds.width, (lines.map { ceil($0.size().width) }.max() ?? 0) + 2 * Self.margin)
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: drawingTop + drawing.bounds.height))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        render(on: AppKitTreeCanvas())
    }

    func render(on canvas: TreeCanvas) {
        for (index, line) in lines.enumerated() {
            canvas.drawLeft(line, at: NSPoint(x: Self.margin, y: Self.margin + CGFloat(index) * (lineHeight + Self.lineSpacing)))
        }
        canvas.translated(by: NSPoint(x: 0, y: drawingTop)) { drawing.render(on: canvas) }
    }
}

/// A drawing as a file: PDF (vector, the text as text), PNG (twice the points, on white) or SVG. Always in the light
/// appearance: a file is read on paper or a white page, whatever the screen's.
@MainActor
enum TreeDrawingExport {
    static func light<T>(_ body: () -> T) -> T {
        var result: T?
        (NSAppearance(named: .aqua) ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance { result = body() }
        return result!
    }

    static func pdf(_ drawing: any TreeDrawing) -> Data {
        drawing.appearance = NSAppearance(named: .aqua)
        return light { drawing.dataWithPDF(inside: drawing.bounds) }
    }

    static func png(_ drawing: any TreeDrawing, scale: CGFloat = 2) -> Data? {
        drawing.appearance = NSAppearance(named: .aqua)
        let size = drawing.bounds.size
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * scale)), pixelsHigh: Int(ceil(size.height * scale)),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        // Points first: the context scales by pixels over points.
        rep.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        light {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            NSColor.white.setFill()
            NSRect(origin: .zero, size: size).fill()
            // The drawing is flipped: y down, the text upright.
            let flip = NSAffineTransform()
            flip.translateX(by: 0, yBy: size.height)
            flip.scaleX(by: 1, yBy: -1)
            flip.concat()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
            drawing.render(on: AppKitTreeCanvas())
            NSGraphicsContext.restoreGraphicsState()
        }
        return rep.representation(using: .png, properties: [:])
    }

    static func svg(_ drawing: any TreeDrawing, title: String, description: [String] = []) -> String {
        let canvas = SVGTreeCanvas()
        drawing.appearance = NSAppearance(named: .aqua)
        light { drawing.render(on: canvas) }
        return canvas.document(size: drawing.bounds.size, title: title, description: description)
    }
}
