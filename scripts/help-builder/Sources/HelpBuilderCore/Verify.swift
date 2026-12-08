import Foundation

/// Checks a built help book: every page has a title, every link inside the book reaches a page (and the heading or
/// anchor it names), every image is there, and the app's help anchors exist once each.
public enum HelpBookCheck {
    public static func problems(in book: URL) -> [String] {
        // Symbolic links resolved, so paths under /var and /private/var (a temporary folder) compare.
        let lproj = book.appendingPathComponent("Contents/Resources/en.lproj").resolvingSymlinksInPath()
        guard let enumerator = FileManager.default.enumerator(at: lproj, includingPropertiesForKeys: nil) else {
            return ["no pages at \(lproj.path)"]
        }
        var pages: [String: String] = [:]
        for case let url as URL in enumerator where url.pathExtension == "html" {
            let relative = String(url.resolvingSymlinksInPath().path.dropFirst(lproj.path.count + 1))
            pages[relative] = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        }
        var problems: [String] = []
        if pages["index.html"]?.contains("name=\"AppleTitle\"") != true { problems.append("index.html: no AppleTitle") }

        let reference = try! NSRegularExpression(pattern: "(href|src)=\"([^\"]*)\"")
        var anchorCount: [String: Int] = [:]
        let named = try! NSRegularExpression(pattern: "<a name=\"([^\"]+)\"></a>")
        for (path, html) in pages.sorted(by: { $0.key < $1.key }) {
            if html.range(of: "<title>\\s*</title>", options: .regularExpression) != nil || !html.contains("<title>") {
                problems.append("\(path): no title")
            }
            for match in named.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                anchorCount[String(html[Range(match.range(at: 1), in: html)!]), default: 0] += 1
            }
            for match in reference.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
                let target = String(html[Range(match.range(at: 2), in: html)!])
                if target.isEmpty { problems.append("\(path): empty link"); continue }
                if target.contains("://") || target.hasPrefix("mailto:") || target.hasPrefix("help:") { continue }
                let (file, fragment) = HelpBook.splitFragment(target)
                let resolved: String
                if file.isEmpty { resolved = path } else {
                    let base = URL(fileURLWithPath: "/" + path).deletingLastPathComponent()
                    resolved = String(URL(fileURLWithPath: file, relativeTo: base).standardized.path.dropFirst())
                }
                if resolved.hasSuffix(".html") {
                    guard let targetHTML = pages[resolved] else { problems.append("\(path): no page \(target)"); continue }
                    let id = String(fragment.dropFirst())
                    if !id.isEmpty, !targetHTML.contains("id=\"\(id)\""), !targetHTML.contains("name=\"\(id)\"") {
                        problems.append("\(path): no anchor \(target)")
                    }
                } else if !FileManager.default.fileExists(atPath: lproj.appendingPathComponent(resolved).path) {
                    problems.append("\(path): no file \(target)")
                }
            }
        }
        for anchor in Set(HelpBook.appAnchors.values) {
            let count = anchorCount[anchor] ?? 0
            if count != 1 && (anchor != "tutorial" || pages["tutorial.html"] != nil) {
                problems.append("help anchor \(anchor): \(count) times")
            }
        }
        return problems
    }
}
