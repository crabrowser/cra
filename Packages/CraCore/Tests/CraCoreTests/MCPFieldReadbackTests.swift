import CraCore
import Foundation
import Testing

struct MCPFieldReadbackTests {
    @Test func additions() {
        let cases: [(String, String, MCPFieldReadback.Reading)] = [
            ("", "", .added("", truncated: false)),
            ("", "![a.png](https://u.invalid/a.png)", .added("![a.png](https://u.invalid/a.png)", truncated: false)),
            ("Draft ", "Draft ![a](u)", .added("![a](u)", truncated: false)),
            ("Draft", "XDraft", .added("X", truncated: false)),
            ("hello world", "hello big world", .added("big ", truncated: false)),
            ("a😀b", "a😀Xb", .added("X", truncated: false)),
            ("secret", "secret", .added("", truncated: false)),
            ("secret", "x", .originalChanged),
            ("secret", "secrt", .originalChanged),
            ("secret", "Secret!", .originalChanged),
            ("hello", "Xhello Y", .originalChanged),
            ("abc", "ab", .originalChanged),
            ("", String(repeating: "x", count: 4001), .added(String(repeating: "x", count: 4000), truncated: true)),
            ("", String(repeating: "😀", count: 4001), .added(String(repeating: "😀", count: 4000), truncated: true))
        ]
        for (baseline, current, expected) in cases {
            var fields = MCPFieldReadback()
            fields.touch(node: 1, document: "a", value: baseline)
            #expect(fields.read(node: 1, document: "a", value: current) == expected)
        }
    }

    @Test func firstTouchAndDocumentLifetime() {
        var fields = MCPFieldReadback()
        #expect(fields.read(node: 1, document: "a", value: "secret") == .notTouched)
        fields.touch(node: 1, document: "a", value: "secret")
        fields.touch(node: 1, document: "a", value: "replacement")
        #expect(fields.read(node: 1, document: "a", value: "secret!") == .added("!", truncated: false))
        #expect(fields.read(node: 1, document: "b", value: "secret!") == .notTouched)
        fields.touch(node: 2, document: "b", value: "new")
        #expect(fields.read(node: 1, document: "a", value: "secret!") == .notTouched)
        #expect(fields.read(node: 1, document: "b", value: "secret!") == .notTouched)
        #expect(fields.read(node: 2, document: "b", value: "new!") == .added("!", truncated: false))
    }

    @Test func boundedWithoutEviction() {
        var fields = MCPFieldReadback()
        for node in 1...101 { fields.touch(node: node, document: "a", value: "original") }
        for node in 1...100 { #expect(fields.read(node: node, document: "a", value: "original!") == .added("!", truncated: false)) }
        #expect(fields.read(node: 101, document: "a", value: "original!") == .notTouched)
        fields.touch(node: 1, document: "a", value: "changed")
        #expect(fields.read(node: 1, document: "a", value: "original!") == .added("!", truncated: false))
    }

    @Test func qualifyingFields() {
        #expect(MCPFieldReadback.qualifies(kind: "field", inputType: ""))
        #expect(!MCPFieldReadback.qualifies(kind: "rich", inputType: ""))
        for type in ["text", "search", "email", "url", "tel", "number", "password", "hidden", "file", "date", "time", "color", "range"] {
            #expect(!MCPFieldReadback.qualifies(kind: "field", inputType: type))
        }
        for kind in ["typed", "frame", "none"] { #expect(!MCPFieldReadback.qualifies(kind: kind, inputType: "text")) }
    }

    @Test func browserFillableFields() {
        for attribute in ["", "off", "OFF", " off "] {
            #expect(!MCPFieldReadback.browserFillable(autocomplete: attribute, autofilled: false))
        }
        for attribute in ["email", "username", "name", "street-address", "on", "one-time-code", "cc-number", "billing cc-number", "CC-CSC", "current-password", "new-password", "off email", "off\tEMAIL\n"] {
            #expect(MCPFieldReadback.browserFillable(autocomplete: attribute, autofilled: false))
        }
        #expect(MCPFieldReadback.browserFillable(autocomplete: "", autofilled: true))
    }

    /// Meta's post scheduler: the hour takes the keys, says 18 in `aria-valuenow` and keeps its own text empty.
    @Test(.bug("https://github.com/crabrowser/cra/issues/2999")) func aSpinButtonThatKeepsNoTextHoldsItsNumber() {
        #expect(MCPFieldReadback.holds("18", value: "", spinNumber: "18"))
        #expect(MCPFieldReadback.holds("00", value: "", spinNumber: "0"), "the minutes")
        #expect(MCPFieldReadback.holds("18", value: "18", spinNumber: nil), "any field, by its text")
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/2999")) func anEditThePageChangedOrRefusedIsStillADifference() {
        #expect(!MCPFieldReadback.holds("77", value: "", spinNumber: "7"), "a number it wouldn't take")
        #expect(!MCPFieldReadback.holds("18", value: "", spinNumber: nil), "not a spin button, or one that says no number")
        #expect(!MCPFieldReadback.holds("18", value: "1018", spinNumber: "18"), "its own text says otherwise")
        #expect(!MCPFieldReadback.holds("noon", value: "", spinNumber: "12"))
        #expect(!MCPFieldReadback.holds("", value: "10", spinNumber: "10"), "not cleared")
    }
}
