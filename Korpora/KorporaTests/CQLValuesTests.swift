import AppKit
import Foundation
import KorporaEngine
import Testing

@testable import Korpora

/// Values completed inside quotes, read from the corpus (`CQLValues`, `CQLValueIndex`), and the pairing that no longer
/// fights taking a value apart (docs/project-plan.md, "Completing values").
@MainActor
struct CQLValuesTests {
    // MARK: Values as typed

    @Test func aValueIsEscapedSoItIsFoundAsItself() {
        #expect(CQLValues.quoted("NOUN") == "NOUN")
        #expect(CQLValues.quoted(".") == #"\."#)
        #expect(CQLValues.quoted("a+b(c)") == #"a\+b\(c\)"#)
        #expect(CQLValues.quoted(#"say "hi""#) == #"say \"hi\""#)
        #expect(CQLValues.quoted("nsubj:pass") == "nsubj:pass")
    }

    @Test func whatIsTypedIsAValueUnlessItIsAPattern() {
        #expect(CQLValues.literalPrefix("NO") == "NO")
        #expect(CQLValues.literalPrefix(#"\."#) == ".")
        #expect(CQLValues.literalPrefix(".*tion") == nil)
        #expect(CQLValues.literalPrefix("(?i)pra") == nil)
    }

    @Test func candidatesKeepFrequencyOrderAndIgnoreCase() {
        let upos = ["NOUN", "PUNCT", "VERB", "ADP", "NUM", "PROPN"]
        #expect(CQLValues.candidates(upos, typed: "") == upos)
        #expect(CQLValues.candidates(upos, typed: "n") == ["NOUN", "NUM"])
        #expect(CQLValues.candidates(upos, typed: "P") == ["PUNCT", "PROPN"])
        #expect(CQLValues.candidates(upos, typed: "NOUN") == nil, "nothing left to complete")
        #expect(CQLValues.candidates(upos, typed: "X") == nil)
        #expect(CQLValues.candidates(upos, typed: "N.*") == nil, "a pattern")
        #expect(CQLValues.candidates([".", ","], typed: "") == [#"\."#, ","], "inserted escaped")
        #expect(CQLValues.candidates(Array(repeating: "a", count: 500), typed: "", limit: 3)?.count == 3)
    }

    @Test func featsComeApartIntoFeaturesByHowManyTokensHaveThem() {
        let feats = CQLValues.features(from: [
            ("_", 100), ("Case=Nom|Number=Sing", 10), ("Case=Acc|Number=Plur", 30), ("Number=Sing", 5), ("Bad", 1),
        ])
        #expect(feats.keys.sorted() == ["Case", "Number"])
        #expect(feats["Case"] == ["Acc", "Nom"])
        #expect(feats["Number"] == ["Plur", "Sing"], "30 against 15")
        #expect(CQLValues.feature(of: "feats/Case")! == ("feats", "Case"))
        #expect(CQLValues.feature(of: "upos") == nil)
    }

    // MARK: Fetched once, offered when they come

    private func index(_ calls: Box) -> CQLValueIndex {
        CQLValueIndex { attribute, limit in
            calls.items.append("\(attribute) \(limit)")
            switch attribute {
            case "upos": return [("NOUN", 9), ("NUM", 3), ("VERB", 5)]
            case "feats": return [("Case=Nom|Number=Sing", 4), ("Case=Gen", 2)]
            default: return []
            }
        }
    }

    final class Box { var items: [String] = [] }

    private func settle() async {
        for _ in 0..<50 { await Task.yield() }
    }

    @Test func valuesAreFetchedOnceAndTheFieldIsToldWhenTheyCome() async {
        let calls = Box()
        let provider = CQLCompletionProvider(attributeNames: ["feats", "form", "upos"], values: index(calls))
        provider.valueExceptions = { [] }
        var told = 0
        provider.onValuesLoaded = { told += 1 }
        let context = CQLCompletionContext.attributeValue(attribute: "upos", typed: "N")
        #expect(provider.candidates(for: context) == nil, "not here yet")
        #expect(provider.candidates(for: context) == nil)
        await settle()
        #expect(told == 1)
        #expect(provider.candidates(for: context) == ["NOUN", "NUM"])
        #expect(calls.items == ["upos \(CQLValues.fetchLimit)"], "asked for once")
        provider.suggestsValues = { false }
        #expect(provider.candidates(for: context) == nil, "switched off in Settings")
    }

    @Test func exceptionsAreNeitherOfferedNorFetched() async {
        let calls = Box()
        let provider = CQLCompletionProvider(attributeNames: ["feats", "form", "upos"], values: index(calls))
        provider.valueExceptions = { ["form", "upos"] }
        #expect(provider.candidates(for: .attributeValue(attribute: "upos", typed: "")) == nil)
        #expect(provider.candidates(for: .attributeValue(attribute: "form", typed: "")) == nil)
        await settle()
        #expect(calls.items.isEmpty, "not fetched either")
        provider.valueExceptions = { ["feats"] }
        #expect(provider.candidates(for: .attributeValue(attribute: "feats/Case", typed: "")) == nil, "a feature of one")
        #expect(CQLValues.exceptions(from: " word,lemma  form, word ") == ["word", "lemma", "form"])
        #expect(CQLValues.exceptions(from: "") == [])
        #expect(AppSettings.defaultQueryValueExceptions == ["word", "lemma", "form"])
    }

    @Test func featuresBecomeNamesAndHaveTheirOwnValues() async {
        let calls = Box()
        let values = index(calls)
        let provider = CQLCompletionProvider(attributeNames: ["feats", "form", "upos"], values: values)
        provider.valueExceptions = { [] }
        values.prefetchFeatures()
        await settle()
        #expect(provider.candidates(for: .attributeName(prefix: "fe")) == ["feats", "feats/Case", "feats/Number"])
        #expect(provider.candidates(for: .featureName(attribute: "feats", prefix: "")) == ["Case", "Number"])
        #expect(provider.candidates(for: .attributeValue(attribute: "feats/Case", typed: "")) == ["Nom", "Gen"])
        #expect(calls.items == ["feats \(CQLValues.featsFetchLimit)"])
    }

    /// The real thing: a corpus imported with pando, its values through `show values`, features split from `feats`.
    @Test func aCorpusValuesComeFromPando() async throws {
        let box = try TestPando.Sandbox()
        guard try await box.buildCorpus("korporavalues", conllu: """
            # sent_id = a
            1\tCats\tcat\tNOUN\t_\tNumber=Plur\t2\tnsubj\t_\t_
            2\tsleep\tsleep\tVERB\t_\tMood=Ind|Tense=Pres\t0\troot\t_\t_
            3\t.\t.\tPUNCT\t_\t_\t2\tpunct\t_\t_

            # sent_id = b
            1\tdogs\tdog\tNOUN\t_\tNumber=Plur\t2\tnsubj\t_\t_
            2\tbark\tbark\tVERB\t_\tMood=Ind|Tense=Pres\t0\troot\t_\t_


            """), TestPando.engine() != nil else { return }
        let provider = CQLCompletionProvider(corpusName: "korporavalues")
        provider.valueExceptions = { [] }
        let context = CQLCompletionContext.attributeValue(attribute: "upos", typed: "")
        _ = provider.candidates(for: context)
        var upos: [String]?
        for _ in 0..<500 where upos == nil {
            try? await Task.sleep(for: .milliseconds(10))
            upos = provider.candidates(for: context)
        }
        #expect(Set(upos?.prefix(2) ?? []) == ["NOUN", "VERB"] && upos?.last == "PUNCT", "most frequent first (two each, then one)")
        #expect(provider.candidates(for: .attributeValue(attribute: "lemma", typed: "")) == nil, "fetched now")
        var dots: [String]?
        for _ in 0..<500 where dots == nil {
            try? await Task.sleep(for: .milliseconds(10))
            dots = provider.candidates(for: .attributeValue(attribute: "lemma", typed: "."))
        }
        #expect(dots == nil, "only `.` itself: nothing left to complete")
        #expect(provider.candidates(for: .attributeValue(attribute: "lemma", typed: "")).map { $0.contains(#"\."#) } == true,
                "a full stop is offered escaped")
        for _ in 0..<500 where provider.candidates(for: .featureName(attribute: "feats", prefix: "")) == nil {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(provider.candidates(for: .featureName(attribute: "feats", prefix: "")) == ["Mood", "Number", "Tense"])
        #expect(provider.candidates(for: .attributeValue(attribute: "feats/Number", typed: "")) == ["Plur"])
    }

    // MARK: Pairing that lets a value be taken apart

    private func typing(_ input: String, in text: String, caret: Int) -> CQLAutoPairing.Action {
        CQLAutoPairing.action(forTyping: input, text: text, selectedRange: NSRange(location: caret, length: 0))
    }

    @Test func aQuoteInsideAValueEndsItInsteadOfOpeningAPair() {
        #expect(typing("\"", in: #"[form="something"]"#, caret: 11) == .passThrough, "[form=\"some|thing\"]")
        #expect(typing("]", in: #"[form="some"thing"]"#, caret: 12) == .passThrough)
        #expect(typing("[", in: #"[form="some"]thing"]"#, caret: 13) == .passThrough, "before a word: no pair")
        #expect(typing("\"", in: #"[form="some"][form=thing"]"#, caret: 19) == .passThrough, "before a word")
    }

    @Test func insideAValueBracketsAreTheValuesOwn() {
        #expect(typing("[", in: #"[form="""#, caret: 7) == .passThrough)
        #expect(typing("(", in: #"[form="a"#, caret: 8) == .passThrough)
        #expect(typing("]", in: #"[form="a]"]"#, caret: 8) == .passThrough, "no stepping over inside a value")
    }

    @Test func pairsStillOpenWhereAPairIsBeingStarted() {
        #expect(typing("[", in: "", caret: 0) == .insert(text: "[]", caretOffset: 1))
        #expect(typing("[", in: "[] ", caret: 3) == .insert(text: "[]", caretOffset: 1))
        #expect(typing("[", in: "[]", caret: 0) == .passThrough, "before a bracket that is there")
        #expect(typing("\"", in: "[form=]", caret: 6) == .insert(text: "\"\"", caretOffset: 1), "before a closer")
        #expect(typing("\"", in: "[form=a]", caret: 7) == .passThrough, "after a letter")
        #expect(typing("(", in: "x)", caret: 0) == .passThrough)
    }

    // MARK: In the field

    private func field() -> (CQLQueryField, NSWindow) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 100), styleMask: [.titled],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let field = CQLQueryField(frame: NSRect(x: 0, y: 0, width: 400, height: 40))
        window.contentView?.addSubview(field)
        field.textView.allowsUndo = true
        field.textView.closesBrackets = { true }
        window.makeFirstResponder(field.textView)
        return (field, window)
    }

    private func type(_ text: String, into view: NSTextView) {
        for character in text { view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }

    @Test func splittingAValueTypesAsItReads() {
        let (field, window) = field()
        defer { window.close() }
        field.text = #"[form="something"]"#
        field.textView.setSelectedRange(NSRange(location: 11, length: 0))
        type(#""][form=""#, into: field.textView)
        #expect(field.text == #"[form="some"][form="thing"]"#)
    }

    @Test func onlyAPairTheFieldJustMadeIsDeletedWhole() {
        let (field, window) = field()
        defer { window.close() }
        let view = field.textView
        type("[", into: view)
        #expect(field.text == "[]")
        view.deleteBackward(nil)
        #expect(field.text == "", "its own pair: both halves")

        field.text = #"[form=""]"#
        view.setSelectedRange(NSRange(location: 7, length: 0))
        view.deleteBackward(nil)
        #expect(field.text == #"[form="]"#, "a pair it didn't make: one character")
    }

    @Test func undoTakesBackJustTheCloser() {
        let (field, window) = field()
        defer { window.close() }
        let view = field.textView
        type("[", into: view)
        #expect(field.text == "[]")
        view.undoManager?.undo()
        #expect(field.text == "[")
    }

    @Test func switchedOffEveryCharacterIsTypedAsItIs() {
        let (field, window) = field()
        defer { window.close() }
        field.textView.closesBrackets = { false }
        type(#"[form="a"]"#, into: field.textView)
        #expect(field.text == #"[form="a"]"#)
        field.text = "[]"
        field.textView.setSelectedRange(NSRange(location: 1, length: 0))
        field.textView.deleteBackward(nil)
        #expect(field.text == "]")
    }
}
