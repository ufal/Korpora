import Cocoa

/// Where the results of an analysis window came from (docs/project-plan.md, "Where results come from"): the
/// concordance, by its current name, and the corpus, query and hits as they were when the results were made. With
/// several concordances open, their frequency, collocation, dispersion and extended-context windows would otherwise
/// look alike. Shown above the results (`AnalysisSourceHeaderView`), in the window title, on printouts, and in exports
/// (rows above the table when the user leaves "Include Source Information" on, and always in the file's metadata).
@MainActor
final class AnalysisSource {
    struct Line: Equatable {
        let label: String
        let value: String

        var text: String { "\(label): \(value)" }
    }

    private weak var document: NSDocument?
    private let nameWhenMade: String
    /// Corpus, query and hits when the results were made.
    let lines: [Line]
    private var nameObservation: NSKeyValueObservation?

    init(document: NSDocument?, name: String, lines: [Line]) {
        self.document = document
        nameWhenMade = name
        self.lines = lines
    }

    /// The concordance's name now (it follows a save or a rename), or the one it had.
    var concordanceName: String { document?.displayName ?? nameWhenMade }

    /// The concordance is still open, so it can be brought forward.
    var concordanceIsOpen: Bool { document.map { !$0.windowControllers.isEmpty } ?? false }

    func showConcordance() {
        document?.showWindows()
    }

    /// Calls `handler` when the concordance gets another name (saved, renamed, moved).
    func onNameChange(_ handler: @escaping @MainActor () -> Void) {
        nameObservation = document?.observe(\.fileURL, options: []) { _, _ in
            MainActor.assumeIsolated { handler() }
        }
    }

    /// Everything to say, with `details` (what the window shows: "Frequencies of: lemma") last.
    func allLines(_ details: [Line] = []) -> [Line] {
        [Line(label: "Concordance", value: concordanceName)] + lines + details
    }

    /// `"Frequencies: lemma — Untitled 3"`: what the window shows, then whose it is.
    func title(_ kind: String) -> String { "\(kind) \u{2014} \(concordanceName)" }

    /// The printout's header: the window's title, then the lines.
    func printHeader(_ kind: String, details: [Line] = []) -> [NSAttributedString] {
        PrintHeader.attributed([title(kind)] + allLines(details).map(\.text))
    }
}

extension ConcordanceDocument {
    /// Where an analysis made from this concordance now comes from.
    func analysisSource() -> AnalysisSource {
        AnalysisSource(document: self, name: displayName, lines: sourceLines)
    }

    /// Corpus, query and hits, for an analysis or an export of the concordance itself.
    var sourceLines: [AnalysisSource.Line] {
        var lines = [AnalysisSource.Line(label: "Corpus", value: corpusLabel),
                     AnalysisSource.Line(label: "Query", value: initialQuery)]
        if !status.isEmpty { lines.append(.init(label: "Hits", value: status)) }
        return lines
    }
}
