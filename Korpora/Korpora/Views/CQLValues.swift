import Foundation
import KorporaEngine

/// The values a query can complete inside quotes (`[upos="N` → `NOUN`, `NUM`), read from the corpus itself: pando keeps
/// every attribute's distinct values (its lexicon), and `show values` lists them most frequent first in milliseconds
/// (`upos`, `deprel`, `feats` of the whole UD collection: under 0.1 s; `form`, 3.1 million distinct: about 1 s). So
/// nothing is indexed ahead: an attribute's values are fetched the first time the caret is in one of its values, kept
/// for the corpus while the app runs, and offered from then on (docs/project-plan.md, "Completing values").
///
/// UD's `feats` (`Case=Nom|Number=Sing`) is also taken apart into its features, which pando queries as
/// `feats/Case="Nom"`: the names `feats/Case` complete where attribute names go, and each feature its values.
enum CQLValues {
    /// The most values kept for one attribute: all of a closed set (`upos`, `deprel`, a feature), the most frequent of
    /// an open one (`form`, `lemma`).
    static let fetchLimit = 20_000
    /// `feats` is read in full to find every feature: a treebank has a few thousand combinations, UD as a whole 54,000.
    static let featsFetchLimit = 200_000
    /// The most offered in one popup.
    static let shownLimit = 200

    /// The attribute holding UD features, `Key=Value|Key=Value`.
    static let featuresAttribute = "feats"

    /// Characters that make a quoted value a regular expression (pando-CQL reference: a quoted value with regex
    /// characters is a regex that must match the whole value).
    static let regexCharacters = Set(#".*+?()[]{}|\^$"#)

    /// A value as it has to be typed in quotes: regex characters escaped (`.` → `\.`) and `"` too, so a value is found
    /// as itself.
    static func quoted(_ value: String) -> String {
        var result = ""
        for character in value {
            if regexCharacters.contains(character) || character == "\"" { result.append("\\") }
            result.append(character)
        }
        return result
    }

    /// What was typed so far inside the quotes, as a value: nil when it is a pattern (an unescaped regex character),
    /// which isn't completed; escapes taken off otherwise.
    static func literalPrefix(_ typed: String) -> String? {
        var result = ""
        var escaped = false
        for character in typed {
            if escaped {
                result.append(character)
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if regexCharacters.contains(character) {
                return nil
            } else {
                result.append(character)
            }
        }
        return result
    }

    /// `values` (most frequent first) that start with `typed`, case ignored, in that order and quoted for insertion;
    /// nil when there is nothing to offer, the typed text is a pattern, or the only match is what's typed already.
    static func candidates(_ values: [String], typed: String, limit: Int = shownLimit) -> [String]? {
        guard let prefix = literalPrefix(typed) else { return nil }
        let lowered = prefix.lowercased()
        var matches: [String] = []
        for value in values where !value.isEmpty {
            guard lowered.isEmpty || value.lowercased().hasPrefix(lowered) else { continue }
            matches.append(value)
            if matches.count == limit { break }
        }
        if matches.count == 1, matches[0] == prefix { return nil }
        return matches.isEmpty ? nil : matches.map(quoted)
    }

    /// The features in `feats` values (most frequent first): each feature's values, ordered by how many tokens have
    /// them. `_` (no features) and anything that isn't `Key=Value` is left out.
    static func features(from values: [(value: String, frequency: Int)]) -> [String: [String]] {
        var counts: [String: [String: Int]] = [:]
        for (value, frequency) in values {
            for pair in value.split(separator: "|") {
                guard let equals = pair.firstIndex(of: "="), equals != pair.startIndex else { continue }
                let key = String(pair[..<equals]), featureValue = String(pair[pair.index(after: equals)...])
                guard !featureValue.isEmpty else { continue }
                counts[key, default: [:]][featureValue, default: 0] += frequency
            }
        }
        return counts.mapValues { values in
            values.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.map(\.key)
        }
    }

    /// Whether `attribute` is one whose values aren't offered: named in `exceptions` itself, or a feature of one named
    /// (`feats/Case` when `feats` is).
    static func isException(_ attribute: String, in exceptions: [String]) -> Bool {
        exceptions.contains(attribute) || feature(of: attribute).map { exceptions.contains($0.attribute) } == true
    }

    /// The exceptions as typed in Settings: names separated by commas or spaces.
    static func exceptions(from text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init).filter { seen.insert($0).inserted }
    }

    /// `feats/Case` → (`feats`, `Case`); nil for a plain attribute.
    static func feature(of attribute: String) -> (attribute: String, feature: String)? {
        guard let slash = attribute.firstIndex(of: "/"), slash != attribute.startIndex,
              attribute.index(after: slash) != attribute.endIndex else { return nil }
        return (String(attribute[..<slash]), String(attribute[attribute.index(after: slash)...]))
    }
}

/// One corpus's attribute values, fetched as they are first wanted and kept while the app runs (shared by every query
/// field on that corpus). `values(of:)` answers at once from what is here, or starts the fetch and answers nil;
/// `onLoad` then runs, so a field can show the popup it couldn't show yet.
@MainActor
final class CQLValueIndex {
    private static var indexes: [String: CQLValueIndex] = [:]

    /// The index of `corpusName`, made the first time it's asked for.
    static func shared(corpusName: String) -> CQLValueIndex {
        if let index = indexes[corpusName] { return index }
        let index = CQLValueIndex(fetch: { attribute, limit in
            let corpus = try await Engines.default.openCorpus(name: corpusName)
            return try await corpus.topAttributeValues(attribute: attribute, limit: limit)
        })
        indexes[corpusName] = index
        return index
    }

    typealias Fetch = (_ attribute: String, _ limit: Int) async throws -> [(value: String, frequency: Int)]

    private let fetch: Fetch
    private var values: [String: [String]] = [:]
    /// UD features of `feats`, once read.
    private(set) var features: [String: [String]]?
    private var loading: Set<String> = []
    private var observers: [(owner: Weak, action: () -> Void)] = []

    private struct Weak {
        weak var object: AnyObject?
    }

    init(fetch: @escaping Fetch) {
        self.fetch = fetch
    }

    /// Runs `action` after each fetch finishes, for as long as `owner` is there.
    func observe(owner: AnyObject, _ action: @escaping () -> Void) {
        observers.append((Weak(object: owner), action))
    }

    /// The values of `attribute` (`upos`, `text_genre`, `feats/Case`), most frequent first; nil while they're fetched.
    /// An attribute that couldn't be read has none.
    func values(of attribute: String) -> [String]? {
        if let feature = CQLValues.feature(of: attribute) {
            guard let features = featuresIfLoaded(of: feature.attribute) else { return nil }
            return features[feature.feature] ?? []
        }
        if let known = values[attribute] { return known }
        load(attribute, limit: CQLValues.fetchLimit) { [weak self] rows in self?.values[attribute] = rows.map(\.value) }
        return nil
    }

    /// The feature names of `attribute` (`Case`, `Number`), sorted; empty until read (and for a corpus without them).
    func featureNames(of attribute: String = CQLValues.featuresAttribute) -> [String] {
        (featuresIfLoaded(of: attribute) ?? [:]).keys.sorted()
    }

    /// Starts reading the features, so their names are there by the time they're typed.
    func prefetchFeatures(of attribute: String = CQLValues.featuresAttribute) {
        _ = featuresIfLoaded(of: attribute)
    }

    private func featuresIfLoaded(of attribute: String) -> [String: [String]]? {
        if let features { return features }
        load("\u{0}features:" + attribute, attribute: attribute, limit: CQLValues.featsFetchLimit) { [weak self] rows in
            self?.features = CQLValues.features(from: rows)
        }
        return nil
    }

    private func load(_ key: String, attribute: String? = nil, limit: Int,
                      store: @escaping ([(value: String, frequency: Int)]) -> Void) {
        guard !loading.contains(key) else { return }
        loading.insert(key)
        let fetch = fetch
        Task { @MainActor [weak self] in
            // A value list is a convenience: one that can't be read is just empty, never an error while typing.
            let rows = (try? await fetch(attribute ?? key, limit)) ?? []
            guard let self else { return }
            store(rows)
            self.loading.remove(key)
            self.observers.removeAll { $0.owner.object == nil }
            for observer in self.observers { observer.action() }
        }
    }
}
