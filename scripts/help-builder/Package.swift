// swift-tools-version:5.9
// Builds Korpora's help book from Markdown: Korpora's own guide (docs/help), pando's query docs (its wiki, at the pando
// the app bundles) and the universal pages of the UD guidelines. Run through scripts/build-help.sh; not part of the app.
// See docs/help.md.

import PackageDescription

let package = Package(
    name: "help-builder",
    platforms: [.macOS(.v13)],
    dependencies: [
        // cmark-gfm (CommonMark with GitHub's tables), escaping text and code correctly; swift-markdown's
        // HTMLFormatter doesn't escape `<` in text, and pando's pages are full of `<` and `>` operators.
        .package(url: "https://github.com/swiftlang/swift-cmark.git", revision: "437611671145d47e6d9679761b8a5987766f4ae5"),
        // For help-shots: imports the tutorial's corpus as the app does.
        .package(path: "../../KorporaEngine"),
    ],
    targets: [
        .target(
            name: "HelpBuilderCore",
            dependencies: [
                .product(name: "cmark-gfm", package: "swift-cmark"),
                .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
            ]
        ),
        .executableTarget(name: "help-builder", dependencies: ["HelpBuilderCore"]),
        // The tutorial's screenshots (scripts/help-screenshots.sh): imports a corpus, finds Korpora's windows.
        .executableTarget(name: "help-shots", dependencies: [.product(name: "KorporaEngine", package: "KorporaEngine")]),
        .testTarget(name: "HelpBuilderTests", dependencies: ["HelpBuilderCore"]),
    ]
)
