import Foundation

/// The HTML around each page, the help book's style sheet, and its Info.plist.
enum Template {
    static func page(_ page: Page, book: HelpBook) -> String {
        let depth = page.path.split(separator: "/").count - 1
        let root = String(repeating: "../", count: depth)
        var head = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="robots" content="anchors">
        <title>\(HTML.escape(page.title))</title>

        """
        if page.path == "index.html" {
            head += "<meta name=\"AppleTitle\" content=\"Korpora Help\">\n"
        }
        let summary = HTML.summary(of: page.body)
        if !summary.isEmpty { head += "<meta name=\"description\" content=\"\(HTML.escape(summary))\">\n" }
        head += "<link rel=\"stylesheet\" href=\"\(root)css/help.css\">\n</head>\n<body>\n"

        var crumbs = ""
        if page.path != "index.html" {
            crumbs = "<nav class=\"crumbs\"><a href=\"\(root)index.html\">Korpora Help</a>"
            if page.path != page.section.index, page.section != .korpora, page.section != .home {
                crumbs += " › <a href=\"\(root)\(page.section.index)\">\(HTML.escape(page.section.title))</a>"
            }
            crumbs += "</nav>\n"
        }
        let anchors = page.anchors.map { "<a name=\"\($0)\"></a>" }.joined()
        let footer = page.footer.isEmpty ? "" : "<footer>\(page.footer)</footer>\n"
        let main = "\n<main>\n" + page.body + "</main>\n"
        return head + crumbs + anchors + main + footer + "</body>\n</html>\n"
    }

    static func infoPlist(_ book: HelpBook) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        \t<key>CFBundleDevelopmentRegion</key>
        \t<string>en</string>
        \t<key>CFBundleIdentifier</key>
        \t<string>cz.cuni.mff.ufal.korpora.help</string>
        \t<key>CFBundleInfoDictionaryVersion</key>
        \t<string>6.0</string>
        \t<key>CFBundleName</key>
        \t<string>Korpora Help</string>
        \t<key>CFBundlePackageType</key>
        \t<string>BNDL</string>
        \t<key>CFBundleShortVersionString</key>
        \t<string>\(book.sources.appVersion)</string>
        \t<key>CFBundleSignature</key>
        \t<string>hbwr</string>
        \t<key>CFBundleVersion</key>
        \t<string>\(book.sources.appBuild)</string>
        \t<key>HPDBookAccessPath</key>
        \t<string>index.html</string>
        \t<key>HPDBookCSIndexPath</key>
        \t<string>Korpora.cshelpindex</string>
        \t<key>HPDBookTitle</key>
        \t<string>Korpora Help</string>
        \t<key>HPDBookType</key>
        \t<string>3</string>
        \t<key>KorporaHelpPandoRef</key>
        \t<string>\(book.sources.pandoRef)</string>
        \t<key>KorporaHelpUDRelease</key>
        \t<string>\(book.sources.udTag)</string>
        </dict>
        </plist>

        """
    }

    static let css = """
    :root {
        color-scheme: light dark;
        --text: #1d1d1f; --secondary: #6e6e73; --link: #0066cc; --rule: #d2d2d7; --code-bg: #f5f5f7;
        --arc: #5a5a60; --label: #8a3ffc; --tag: #6e6e73; --bg: #ffffff;
    }
    @media (prefers-color-scheme: dark) {
        :root {
            --text: #f5f5f7; --secondary: #a1a1a6; --link: #4da3ff; --rule: #424245; --code-bg: #2c2c2e;
            --arc: #b0b0b5; --label: #c69dff; --tag: #a1a1a6; --bg: #1e1e1e;
        }
    }
    html { background: var(--bg); }
    body {
        font: 13px/1.5 -apple-system, "Helvetica Neue", sans-serif; color: var(--text); background: var(--bg);
        margin: 0 auto; padding: 16px 28px 32px; max-width: 760px;
    }
    a { color: var(--link); text-decoration: none; }
    a:hover { text-decoration: underline; }
    h1 { font-size: 22px; font-weight: 600; margin: 8px 0 12px; }
    h2 { font-size: 17px; font-weight: 600; margin: 24px 0 8px; }
    h3 { font-size: 14px; font-weight: 600; margin: 20px 0 6px; }
    h4 { font-size: 13px; font-weight: 600; margin: 16px 0 4px; }
    h2.release { border-top: 1px solid var(--rule); padding-top: 16px; }
    code, pre { font: 12px/1.45 ui-monospace, "SF Mono", Menlo, monospace; }
    code { background: var(--code-bg); border-radius: 4px; padding: 1px 4px; }
    pre { background: var(--code-bg); border-radius: 6px; padding: 8px 12px; overflow-x: auto; }
    pre code { background: none; padding: 0; }
    table { border-collapse: collapse; margin: 8px 0 16px; }
    th, td { border: 1px solid var(--rule); padding: 4px 8px; text-align: left; vertical-align: top; }
    th { font-weight: 600; }
    table.index td { border: none; border-bottom: 1px solid var(--rule); }
    img { max-width: 100%; height: auto; }
    figure.screenshot { margin: 12px 0; text-align: center; }
    figure.screenshot figcaption { color: var(--secondary); font-size: 12px; }
    blockquote { margin: 8px 0; padding: 2px 12px; border-left: 3px solid var(--rule); color: var(--secondary); }
    hr { border: none; border-top: 1px solid var(--rule); margin: 20px 0; }
    nav.crumbs { font-size: 12px; color: var(--secondary); margin-bottom: 8px; }
    footer { margin-top: 32px; padding-top: 8px; border-top: 1px solid var(--rule); font-size: 11px; color: var(--secondary); }
    ul.pages li { margin: 4px 0; }
    figure.arcs { margin: 8px 0 12px; overflow-x: auto; }
    svg.arcs text { font: 13px -apple-system, sans-serif; text-anchor: middle; fill: var(--text); }
    svg.arcs text.tag { font-size: 10px; fill: var(--tag); }
    svg.arcs text.label { font-size: 10px; fill: var(--label); }
    svg.arcs text.wordgloss { font-size: 10px; font-style: italic; fill: var(--secondary); }
    svg.arcs text.gloss { font-style: italic; text-anchor: start; fill: var(--secondary); }
    svg.arcs path.arc { fill: none; stroke: var(--arc); stroke-width: 1; }
    svg.arcs path.head { fill: var(--arc); }
    svg.arcs rect.labelbg { fill: var(--bg); }
    details.conllu summary { color: var(--secondary); font-size: 12px; cursor: pointer; }
    .typeindex td { font-size: 12px; }

    """
}
