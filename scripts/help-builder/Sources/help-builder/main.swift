import Foundation
import HelpBuilderCore

// help-builder build --out Korpora.help --korpora DIR --release-notes DIR --pando-wiki DIR --pando-ref REF
//                    --ud-docs DIR --ud-tag TAG --version V --build N
// help-builder check Korpora.help
// Run through scripts/build-help.sh (docs/help.md).

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("help-builder: \(message)\n".utf8))
    exit(1)
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else { fail("usage: help-builder build … | check BOOK") }
arguments.removeFirst()

switch command {
case "check":
    guard let path = arguments.first else { fail("check: which book?") }
    let problems = HelpBookCheck.problems(in: URL(fileURLWithPath: path))
    for problem in problems { print("  \(problem)") }
    if !problems.isEmpty { fail("\(problems.count) problem(s) in \(path)") }
    print("help book complete: \(path)")
case "build":
    var options: [String: String] = [:]
    var index = 0
    while index + 1 < arguments.count, arguments[index].hasPrefix("--") {
        options[String(arguments[index].dropFirst(2))] = arguments[index + 1]
        index += 2
    }
    func option(_ name: String) -> String {
        guard let value = options[name] else { fail("build: --\(name) is needed") }
        return value
    }
    func directory(_ name: String) -> URL { URL(fileURLWithPath: option(name), isDirectory: true) }
    let sources = BookSources(korpora: directory("korpora"), releaseNotes: directory("release-notes"),
                              pandoWiki: directory("pando-wiki"), pandoRef: option("pando-ref"),
                              udDocs: directory("ud-docs"), udTag: option("ud-tag"),
                              appVersion: option("version"), appBuild: option("build"))
    var book = HelpBook(sources: sources)
    do {
        try book.build(into: URL(fileURLWithPath: option("out"), isDirectory: true))
    } catch {
        fail("\(error)")
    }
    for warning in book.warnings { print("  warning: \(warning)") }
default:
    fail("unknown command \(command)")
}
