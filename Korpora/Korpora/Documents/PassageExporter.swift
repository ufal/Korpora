import Cocoa

/// A passage of text (Extended Context) as a file: plain text, RTF or Word. The source lines come first, small and
/// grey, then an empty line and the passage with the match and its nodes in their colours. The window's colours adapt
/// to dark mode; in a file they are fixed as they look in light mode, so white text never lands on a white page.
/// RTF and Word also get the title and the source in their document properties.
enum PassageExporter {
    static func data(_ passage: NSAttributedString, format: ExportFormatOption, title: String,
                     source: [AnalysisSource.Line], metadata: [AnalysisSource.Line]) throws -> Data {
        if format == .plainText {
            let text = (source.isEmpty ? "" : source.map(\.text).joined(separator: "\n") + "\n\n") + passage.string + "\n"
            return Data(text.utf8)
        }
        let document = NSMutableAttributedString()
        if !source.isEmpty {
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10),
                                                             .foregroundColor: NSColor.darkGray]
            document.append(NSAttributedString(string: source.map(\.text).joined(separator: "\n") + "\n\n",
                                               attributes: attributes))
        }
        document.append(fixedColours(passage))
        var properties: [NSAttributedString.DocumentAttributeKey: Any] = [
            .title: title,
            .comment: metadata.map(\.text).joined(separator: "\n"),
        ]
        let range = NSRange(location: 0, length: document.length)
        switch format {
        case .rtf:
            properties[.documentType] = NSAttributedString.DocumentType.rtf
        case .docx:
            properties[.documentType] = NSAttributedString.DocumentType.officeOpenXML
        default:
            throw CocoaError(.fileWriteUnsupportedScheme)
        }
        return try document.data(from: range, documentAttributes: properties)
    }

    /// A colour as `RRGGBB`, as it looks in light mode (for a workbook's styled cells).
    static func hex(_ colour: NSColor) -> String {
        var result = "000000"
        (NSAppearance(named: .aqua) ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance {
            guard let rgb = colour.usingColorSpace(.sRGB) else { return }
            func byte(_ value: CGFloat) -> Int { Int((max(0, min(1, value)) * 255).rounded()) }
            result = String(format: "%02X%02X%02X", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
        }
        return result
    }

    /// Dynamic colours (label colour, accent) as they are in light mode.
    static func fixedColours(_ text: NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: text)
        let light = NSAppearance(named: .aqua) ?? NSAppearance.currentDrawing()
        light.performAsCurrentDrawingAppearance {
            result.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: result.length)) { value, range, _ in
                guard let colour = value as? NSColor, let fixed = colour.usingColorSpace(.sRGB) else { return }
                result.addAttribute(.foregroundColor, value: fixed, range: range)
            }
        }
        return result
    }
}
