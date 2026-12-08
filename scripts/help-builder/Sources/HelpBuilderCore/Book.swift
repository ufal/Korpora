import Foundation

/// Where the help book's sources are, and what it is made from.
public struct BookSources {
    /// Korpora's own pages (`docs/help`): `index.md` is the landing page, `query-language.md` and
    /// `universal-dependencies.md` open those sections, the rest are the guide. Images in `images/`.
    public var korpora: URL
    /// `docs/release-notes`: `<version>.md` each, newest first on the What's New page.
    public var releaseNotes: URL
    /// The pando wiki at the pando the app bundles, and that commit.
    public var pandoWiki: URL
    public var pandoRef: String
    /// A checkout of UniversalDependencies/docs at a release tag, and that tag.
    public var udDocs: URL
    public var udTag: String
    /// The app's version and build: the help book's version, so Help Viewer drops its cached pages on an update.
    public var appVersion: String
    public var appBuild: String

    public init(korpora: URL, releaseNotes: URL, pandoWiki: URL, pandoRef: String, udDocs: URL, udTag: String,
                appVersion: String, appBuild: String) {
        self.korpora = korpora; self.releaseNotes = releaseNotes; self.pandoWiki = pandoWiki; self.pandoRef = pandoRef
        self.udDocs = udDocs; self.udTag = udTag; self.appVersion = appVersion; self.appBuild = appBuild
    }
}

/// A finished page of the book.
struct Page {
    /// Path inside the book's `en.lproj`, e.g. `query/PANDO-CQL.html`.
    var path: String
    var title: String
    var body: String
    var section: Section
    /// Apple help anchor names on this page, for `NSHelpManager.openHelpAnchor` (see `HelpAnchor` in the app).
    var anchors: [String] = []
    var footer: String = ""
}

enum Section: String {
    case home, korpora, query, ud, news

    var title: String {
        switch self {
        case .home: "Korpora Help"
        case .korpora: "Using Korpora"
        case .query: "Query Language"
        case .ud: "Universal Dependencies"
        case .news: "What’s New"
        }
    }

    var index: String {
        switch self {
        case .home: "index.html"
        case .korpora: "index.html#using-korpora"
        case .query: "query/index.html"
        case .ud: "ud/index.html"
        case .news: "whats-new.html"
        }
    }
}

public enum HelpBookError: Error, CustomStringConvertible {
    case missing(String)
    public var description: String {
        switch self { case .missing(let what): "missing: \(what)" }
    }
}

/// Builds the help book (`Korpora.help`) from its sources.
public struct HelpBook {
    public let sources: BookSources
    public private(set) var warnings: [String] = []
    var pages: [Page] = []

    public init(sources: BookSources) { self.sources = sources }

    /// The pando wiki pages a user of Korpora reads, in this order, with their titles in the section's list. The rest
    /// (installing pando, its command line and server, the index layout, TEITOK, benchmarks) is for pando's own users;
    /// links to them go to GitHub.
    static let pandoPages: [(file: String, summary: String)] = [
        ("PANDO-CQL", "A tutorial: tokens, regular expressions, names, dependencies, regions, counting."),
        ("PANDO-CQL-Reference", "Everything the query language has, in one reference."),
        ("Dependency-Queries", "Heads and dependents: >, <, >>, ~, child and parent restrictions."),
        ("Query-Language-and-CQL", "The dialects: CWB/CQP, Manatee (KonText, Sketch Engine), PML-TQ, TIGER."),
        ("Multivalue-Attributes", "Attributes with several values, and UD's feats."),
        ("Collocations-and-Keyness", "Collocations and keyness."),
        ("Overlapping-and-Nested-Regions", "Regions inside regions, and regions that overlap."),
        ("Constituency-and-Nested-Regions", "Phrase-structure trees as nested regions."),
        ("Aligned-Corpora-and-Parallel-Queries", "Parallel corpora."),
    ]

    /// Help anchors the app opens (Korpora's `HelpAnchor`): page path -> anchor name.
    static let appAnchors: [String: String] = [
        "index.html": "korpora-help",
        "query/index.html": "query-language",
        "query/Dependency-Queries.html": "dependency-queries",
        "query/Query-Language-and-CQL.html": "query-dialects",
        "ud/index.html": "ud-guidelines",
        "whats-new.html": "whats-new",
        "tutorial.html": "tutorial",
    ]

    // MARK: Building

    public mutating func build(into book: URL) throws {
        pages = []
        let pandoList = try buildPando()
        let udLists = try buildUD()
        try buildKorpora(pandoList: pandoList, udLists: udLists)
        try buildNews()
        for index in pages.indices { pages[index].anchors += Self.appAnchors[pages[index].path].map { [$0] } ?? [] }
        dropMissingFragments()
        try write(into: book)
    }

    // MARK: pando

    private mutating func buildPando() throws -> String {
        var list = ""
        for (file, summary) in Self.pandoPages {
            let url = sources.pandoWiki.appendingPathComponent(file + ".md")
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                warnings.append("pando wiki has no \(file).md at \(sources.pandoRef)")
                continue
            }
            var renderer = MarkdownRenderer()
            renderer.link = { [ref = sources.pandoRef] url, _ in Self.pandoLink(url, ref: ref) }
            let body = HTML.addHeadingIDs(renderer.render(text))
            let title = Self.firstHeading(body) ?? file
            pages.append(Page(path: "query/\(file).html", title: title, body: body, section: .query,
                              footer: "From the <a href=\"https://github.com/ufal/pando/blob/\(sources.pandoRef)/wiki/\(file).md\">pando "
                                  + "wiki</a> at the pando Korpora bundles (\(HTML.escape(sources.pandoRef))). pando: © Institute of Formal "
                                  + "and Applied Linguistics, Charles University, MIT licence."))
            list += "<li><a href=\"\(file).html\">\(HTML.escape(title))</a>: \(HTML.escape(summary))</li>\n"
        }
        return list.isEmpty ? "" : "<ul class=\"pages\">\n\(list)</ul>\n"
    }

    static func pandoLink(_ url: String, ref: String) -> String {
        if url.isEmpty || url.hasPrefix("#") || url.contains("://") || url.hasPrefix("mailto:") { return url }
        let (path, fragment) = splitFragment(url)
        let name = (path as NSString).lastPathComponent
        if path.hasSuffix(".md"), !path.contains("/"),
           pandoPages.contains(where: { $0.file + ".md" == name }) {
            return name.replacingOccurrences(of: ".md", with: ".html") + fragment
        }
        // Another wiki page, or the repo (`../dev/PMLTQ-ROADMAP.md`): on GitHub, at the same commit.
        let resolved = URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: "/wiki/")).standardized.path
        return "https://github.com/ufal/pando/blob/\(ref)\(resolved)\(fragment)"
    }

    // MARK: UD

    struct UDEntry { var name: String; var file: String; var title: String; var shortdef: String }

    /// The universal pages: POS tags, relations, features (one page each), and the overview pages that aren't
    /// lists made by the UD site's templates.
    static let udCollections: [(folder: String, kind: String)] = [("_u-pos", "pos"), ("_u-dep", "dep"), ("_u-feat", "feat")]
    static let udOverview = ["introduction.md", "format.md", "_u-overview/morphology.md", "_u-overview/syntax.md",
                             "_u-overview/simple-syntax.md", "_u-overview/nominal-syntax.md", "_u-overview/complex-syntax.md",
                             "_u-overview/specific-syntax.md", "_u-overview/comparatives.md", "_u-overview/enhanced-syntax.md",
                             "_u-overview/tokenization.md", "_u-overview/feat-layers.md", "_u-overview/typos.md"]

    var udEntries: [String: [UDEntry]] = [:]

    private mutating func buildUD() throws -> [String: String] {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: sources.udDocs.appendingPathComponent("_u-pos").path) else {
            throw HelpBookError.missing("the UD docs at \(sources.udDocs.path)")
        }
        // First the names, so links between the pages resolve.
        for (folder, kind) in Self.udCollections {
            let files = try fileManager.contentsOfDirectory(atPath: sources.udDocs.appendingPathComponent(folder).path)
                .filter { $0.hasSuffix(".md") }.sorted()
            udEntries[kind] = files.compactMap { file in
                guard let text = try? String(contentsOf: sources.udDocs.appendingPathComponent(folder).appendingPathComponent(file), encoding: .utf8)
                else { return nil }
                let fields = splitFrontMatter(text).fields
                let name = fields["title"] ?? String(file.dropLast(3))
                let base = String(file.dropLast(3)).replacingOccurrences(of: "_", with: "")
                return UDEntry(name: name, file: base, title: name, shortdef: fields["shortdef"] ?? "")
            }
        }
        var trees = 0, failed = 0
        func renderer(at sitePath: String) -> MarkdownRenderer {
            var renderer = MarkdownRenderer()
            let entries = udEntries
            // Links are rewritten in the finished HTML (`udBody`), where the ones written as HTML are too.
            renderer.link = { url, _ in url }
            renderer.image = { url in url }
            renderer.sitePath = sitePath
            renderer.linkInHTML = { url, text in Self.udLink(url, text: text, sitePath: sitePath, entries: entries) }
            renderer.codeBlock = { info, code in
                let sentences = info == "sdparse" ? ArcNotation.sdparse(code) : info == "conllu" ? ArcNotation.conllu(code) : nil
                guard info == "sdparse" || info == "conllu" else { return nil }
                guard let sentences else { failed += 1; return nil }
                trees += sentences.count
                var html = ArcSVG.render(sentences)
                if info == "conllu" { html += "\n<details class=\"conllu\"><summary>CoNLL-U</summary><pre><code>\(HTML.escape(code))</code></pre></details>" }
                return html
            }
            return renderer
        }
        for (folder, kind) in Self.udCollections {
            for entry in udEntries[kind]! {
                let fileName = (try fileManager.contentsOfDirectory(atPath: sources.udDocs.appendingPathComponent(folder).path))
                    .first { $0.dropLast(3).replacingOccurrences(of: "_", with: "") == entry.file && $0.hasSuffix(".md") }!
                let text = try String(contentsOf: sources.udDocs.appendingPathComponent(folder).appendingPathComponent(fileName), encoding: .utf8)
                let body = Self.udBody(splitFrontMatter(text).body, renderer: renderer(at: "u/\(kind)/"))
                let heading = "<h1><code>\(HTML.escape(entry.name))</code>: \(HTML.escape(entry.shortdef))</h1>\n"
                let online = "https://universaldependencies.org/u/\(kind)/\(entry.file).html"
                pages.append(Page(path: "ud/\(kind)/\(entry.file).html", title: "\(entry.name): \(entry.shortdef)", body: heading + body,
                                  section: .ud, footer: udFooter(online)))
            }
        }
        for file in Self.udOverview {
            let url = sources.udDocs.appendingPathComponent(file)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { warnings.append("UD docs have no \(file)"); continue }
            let (fields, markdown) = splitFrontMatter(text)
            let name = ((file as NSString).lastPathComponent as NSString).deletingPathExtension
            let sitePath = file.hasPrefix("_u-overview/") ? "u/overview/" : ""
            var body = Self.udBody(markdown, renderer: renderer(at: sitePath))
            let title = fields["title"] ?? Self.firstHeading(body) ?? name
            if Self.firstHeading(body) == nil { body = "<h1>\(HTML.escape(title))</h1>\n" + body }
            pages.append(Page(path: "ud/overview/\(name).html", title: title, body: body, section: .ud,
                              footer: udFooter("https://universaldependencies.org/\(sitePath)\(name).html")))
        }
        if failed > 0 { warnings.append("UD: \(failed) example(s) couldn't be drawn and stay as text (\(trees) drawn)") }

        var lists: [String: String] = [:]
        for (_, kind) in Self.udCollections {
            var rows = ""
            for entry in udEntries[kind]!.sorted(by: { $0.name.lowercased() < $1.name.lowercased() }) {
                rows += "<tr><td><a href=\"\(kind)/\(entry.file).html\"><code>\(HTML.escape(entry.name))</code></a></td><td>\(HTML.escape(entry.shortdef))</td></tr>\n"
            }
            lists[kind] = "<table class=\"index\">\n\(rows)</table>\n"
        }
        var overview = ""
        for page in pages where page.path.hasPrefix("ud/overview/") {
            overview += "<li><a href=\"\(page.path.dropFirst(3))\">\(HTML.escape(page.title))</a></li>\n"
        }
        lists["overview"] = "<ul class=\"pages\">\n\(overview)</ul>\n"
        return lists
    }

    private func udFooter(_ online: String) -> String {
        "From the <a href=\"\(online)\">Universal Dependencies guidelines</a>, release \(HTML.escape(sources.udTag)) "
            + "(<a href=\"https://github.com/UniversalDependencies/docs\">UniversalDependencies/docs</a>, Apache License 2.0, "
            + "© the UD contributors). The examples are drawn by Korpora from the guidelines’ own notation."
    }

    /// A UD page's Markdown: the Jekyll/Liquid tags dropped, the `<div class="sd-parse">` examples (raw HTML in the
    /// page) turned into fenced `sdparse` blocks so they are drawn too.
    static func udBody(_ markdown: String, renderer: MarkdownRenderer) -> String {
        var text = markdown.replacingOccurrences(of: "\\{%.*?%\\}", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\{\\{.*?\\}\\}", with: "", options: .regularExpression)
        let div = try! NSRegularExpression(pattern: "<div[^>]*class=\"sd-parse\"[^>]*>\\s*(.*?)\\s*</div>", options: [.dotMatchesLineSeparators])
        text = div.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "\n~~~ sdparse\n$1\n~~~\n")
        var html = renderer.render(text)
        if let link = renderer.linkInHTML {
            html = HTML.rewriteLinks(html, link: link) { url in
                url.contains("://") || url.hasPrefix("data:") ? url
                    : "https://universaldependencies.org/" + URL(fileURLWithPath: url, relativeTo: URL(fileURLWithPath: "/" + renderer.sitePath))
                        .standardized.path.dropFirst()
            }
        }
        return HTML.addHeadingIDs(html)
    }

    /// A link on a UD page (whose place on the UD site is `sitePath`, e.g. `u/dep/`), to a bundled page or online.
    static func udLink(_ url: String, text: String, sitePath: String, entries: [String: [UDEntry]]) -> String {
        let here = sitePath.split(separator: "/").last.map(String.init) ?? ""
        // Our page for a site path `u/<kind>/<name>`, relative to the page linking (always two folders deep, or
        // one for the overview pages, which live in ud/overview/).
        func local(_ kind: String, _ name: String, _ fragment: String = "") -> String? {
            let name = name.hasSuffix(".html") ? String(name.dropLast(5)) : name
            if kind == "overview" {
                return "../overview/\(name).html\(fragment)"
            }
            guard let entry = entries[kind]?.first(where: { $0.file == name || $0.name == name }) else { return nil }
            return "../\(kind)/\(entry.file).html\(fragment)"
        }
        func byName(_ word: String) -> String? {
            // `[PROPN]()`, `[nsubj:pass]()`, `[Case]()`, `[Case=Nom]()`: tried in the page's own kind first.
            var kinds = ["pos", "dep", "feat"]
            if let own = kinds.firstIndex(of: here) { kinds.swapAt(0, own) }
            let parts = word.split(separator: "=", maxSplits: 1).map(String.init)
            for kind in kinds {
                if let entry = entries[kind]?.first(where: { $0.name == parts[0] }) {
                    return "../\(kind)/\(entry.file).html" + (parts.count == 2 ? "#\(parts[1])" : "")
                }
            }
            return nil
        }
        if url.isEmpty {
            return byName(text.trimmingCharacters(in: .whitespaces)) ?? "https://universaldependencies.org/u/\(here)/"
        }
        if url.hasPrefix("#") || url.contains("://") || url.hasPrefix("mailto:") { return url }
        let (path, fragment) = splitFragment(url)
        // The site's path of the target.
        var site: String
        if let collection = path.range(of: "^[a-z]+-(pos|dep|feat|overview)/", options: .regularExpression) {
            // A Jekyll collection (`u-feat/Case`, `tr-pos/ADV`): `u/feat/Case.html` from the site's root.
            let name = path[collection].dropLast()
            site = name.replacingOccurrences(of: "-", with: "/") + "/" + path[collection.upperBound...]
        } else if path.hasPrefix("/") {
            site = String(path.dropFirst())
        } else {
            site = String(URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: "/" + sitePath)).standardized.path.dropFirst())
        }
        let parts = site.split(separator: "/").map(String.init)
        if parts.count >= 2, parts[0] == "u", ["pos", "dep", "feat", "overview"].contains(parts[1]) {
            if parts.count == 2 || parts[2] == "index.html" || parts[2].hasSuffix("-index.html") || parts[2].hasSuffix("-all.html") {
                // Every UD page is one folder below ud/, where the index is (with the lists at #pos, #dep, #feat).
                let anchor = ["pos", "dep", "feat"].contains(parts[1]) ? "#\(parts[1])" : ""
                return "../index.html\(anchor)"
            }
            if let found = local(parts[1], parts[2], fragment), parts[1] != "overview" || Self.udOverview.contains("_u-overview/" + parts[2].replacingOccurrences(of: ".html", with: ".md")) {
                return found
            }
        }
        if parts.count == 2, parts[0] == "u", let found = byName(parts[1].replacingOccurrences(of: ".html", with: "")) { return found + fragment }
        if parts.count == 1, let found = byName(parts[0].replacingOccurrences(of: ".html", with: "")) { return found + fragment }
        if parts.count == 1, ["introduction.html", "format.html"].contains(parts[0]) {
            return "../overview/\(parts[0])\(fragment)"
        }
        let online = site.isEmpty ? "" : (site.hasSuffix("/") || site.hasSuffix(".html") || site.contains(".") ? site : site + ".html")
        return "https://universaldependencies.org/\(online)\(fragment)"
    }

    // MARK: Korpora's own pages and What's New

    private mutating func buildKorpora(pandoList: String, udLists: [String: String]) throws {
        let fileManager = FileManager.default
        let files = ((try? fileManager.contentsOfDirectory(atPath: sources.korpora.path)) ?? []).filter { $0.hasSuffix(".md") }.sorted()
        guard files.contains("index.md") else { throw HelpBookError.missing("\(sources.korpora.path)/index.md") }
        var guide: [(path: String, title: String, order: Int)] = []
        for file in files {
            let text = try String(contentsOf: sources.korpora.appendingPathComponent(file), encoding: .utf8)
            let (fields, markdown) = splitFrontMatter(text)
            let name = String(file.dropLast(3))
            var renderer = MarkdownRenderer()
            let prefix = ["query-language": "../", "universal-dependencies": "../"][name] ?? ""
            renderer.link = { url, _ in Self.korporaLink(url, prefix: prefix) }
            renderer.image = { url in url.contains("://") ? url : prefix + url }
            var body = Self.sizeImages(HTML.addHeadingIDs(renderer.render(markdown)), in: sources.korpora, prefix: prefix)
            let title = fields["title"] ?? Self.firstHeading(body) ?? name
            switch name {
            case "index":
                pages.append(Page(path: "index.html", title: "Korpora Help", body: body, section: .home))
            case "query-language":
                body = body.replacingOccurrences(of: "<!-- pages -->", with: pandoList)
                pages.append(Page(path: "query/index.html", title: title, body: body, section: .query))
            case "universal-dependencies":
                for (kind, list) in udLists { body = body.replacingOccurrences(of: "<!-- \(kind) -->", with: list) }
                pages.append(Page(path: "ud/index.html", title: title, body: body, section: .ud))
            default:
                pages.append(Page(path: "\(name).html", title: title, body: body, section: .korpora))
                guide.append(("\(name).html", title, Int(fields["order"] ?? "") ?? 100))
            }
        }
        // The landing page lists the guide where it says `<!-- guide -->`.
        let list = guide.sorted { ($0.order, $0.title) < ($1.order, $1.title) }
            .map { "<li><a href=\"\($0.path)\">\(HTML.escape($0.title))</a></li>" }.joined(separator: "\n")
        if let home = pages.firstIndex(where: { $0.path == "index.html" }) {
            pages[home].body = pages[home].body.replacingOccurrences(of: "<!-- guide -->", with: "<ul class=\"pages\">\n\(list)\n</ul>")
        }
    }

    /// The screenshots are taken at 2x: each PNG of the guide is shown at half its width in pixels (and no wider than the
    /// page, by the CSS).
    static func sizeImages(_ html: String, in folder: URL, prefix: String) -> String {
        let img = try! NSRegularExpression(pattern: "<img src=\"([^\"]+\\.png)\"")
        return HTML.replace(img, in: html) { groups in
            let source = String(groups[1].dropFirst(prefix.count))
            guard let width = pngWidth(folder.appendingPathComponent(source)) else { return groups[0] }
            return "<img width=\"\(width / 2)\" src=\"\(groups[1])\""
        }
    }

    /// The width from a PNG's header (IHDR, big-endian at byte 16).
    static func pngWidth(_ url: URL) -> Int? {
        guard let handle = try? FileHandle(forReadingFrom: url), let data = try? handle.read(upToCount: 24), data.count == 24,
              data.starts(with: [0x89, 0x50, 0x4E, 0x47]) else { return nil }
        return data[16..<20].reduce(0) { $0 << 8 | Int($1) }
    }

    static func korporaLink(_ url: String, prefix: String) -> String {
        if url.isEmpty || url.hasPrefix("#") || url.contains("://") || url.hasPrefix("mailto:") || url.hasPrefix("help:") { return url }
        let (path, fragment) = splitFragment(url)
        let special = ["query-language.md": "query/index.html", "universal-dependencies.md": "ud/index.html", "index.md": "index.html"]
        if let target = special[path] { return prefix + target + fragment }
        if path.hasSuffix(".md") { return prefix + path.dropLast(3) + ".html" + fragment }
        return prefix + path + fragment
    }

    private mutating func buildNews() throws {
        let fileManager = FileManager.default
        let files = ((try? fileManager.contentsOfDirectory(atPath: sources.releaseNotes.path)) ?? []).filter { $0.hasSuffix(".md") }
        // Newest first: versions compared number by number.
        let sorted = files.sorted { a, b in
            let x = a.dropLast(3).split(separator: ".").compactMap { Int($0) }, y = b.dropLast(3).split(separator: ".").compactMap { Int($0) }
            return x.lexicographicallyPrecedes(y) == false && x != y
        }
        var body = "<h1>What’s New in Korpora</h1>\n"
        for file in sorted {
            let text = try String(contentsOf: sources.releaseNotes.appendingPathComponent(file), encoding: .utf8)
            let html = MarkdownRenderer().render(text).replacingOccurrences(of: "<h2>", with: "<h2 class=\"release\">")
            body += html
        }
        pages.append(Page(path: "whats-new.html", title: "What’s New in Korpora", body: HTML.addHeadingIDs(body), section: .news))
    }

    /// A link to a heading the target page doesn't have (UD's ExtPos page links values it has no section for) goes
    /// to the page instead.
    private mutating func dropMissingFragments() {
        var bodies: [String: String] = [:]
        for page in pages { bodies[page.path] = page.body + page.anchors.map { "name=\"\($0)\"" }.joined() }
        var dropped = 0
        for index in pages.indices {
            let path = pages[index].path
            pages[index].body = HTML.rewriteLinks(pages[index].body, link: { url, _ in
                guard !url.contains("://"), let hash = url.firstIndex(of: "#") else { return url }
                let file = String(url[..<hash]), id = String(url[url.index(after: hash)...])
                let target: String
                if file.isEmpty { target = path } else {
                    let base = URL(fileURLWithPath: "/" + path).deletingLastPathComponent()
                    target = String(URL(fileURLWithPath: file, relativeTo: base).standardized.path.dropFirst())
                }
                guard let body = bodies[target], !body.contains("id=\"\(id)\""), !body.contains("name=\"\(id)\"") else { return url }
                dropped += 1
                return file.isEmpty ? "#" : file
            }, image: { $0 })
        }
        if dropped > 0 { warnings.append("\(dropped) link(s) to a missing heading now go to the page") }
    }

    // MARK: Writing

    private func write(into book: URL) throws {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: book)
        let resources = book.appendingPathComponent("Contents/Resources")
        let lproj = resources.appendingPathComponent("en.lproj")
        try fileManager.createDirectory(at: lproj, withIntermediateDirectories: true)
        for page in pages {
            let url = lproj.appendingPathComponent(page.path)
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Template.page(page, book: self).write(to: url, atomically: true, encoding: .utf8)
        }
        try fileManager.createDirectory(at: lproj.appendingPathComponent("css"), withIntermediateDirectories: true)
        try Template.css.write(to: lproj.appendingPathComponent("css/help.css"), atomically: true, encoding: .utf8)
        let images = sources.korpora.appendingPathComponent("images")
        if fileManager.fileExists(atPath: images.path) {
            try fileManager.copyItem(at: images, to: lproj.appendingPathComponent("images"))
        }
        try Template.infoPlist(self).write(to: book.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)
    }

    // MARK: Helpers

    static func splitFragment(_ url: String) -> (String, String) {
        guard let hash = url.firstIndex(of: "#") else { return (url, "") }
        return (String(url[..<hash]), String(url[hash...]))
    }

    static func firstHeading(_ html: String) -> String? {
        guard let range = html.range(of: "<h1[^>]*>(.*?)</h1>", options: .regularExpression) else { return nil }
        let text = HTML.text(of: String(html[range])).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
