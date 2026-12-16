// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

@testable import ElementX
import SwiftUI
import Testing

struct NitroCaptionEmojiTests {
    @Test("Custom emoji preserve Markdown formatting and stay literal in code")
    func formattedCaption() throws {
        let emoji = try CustomEmoji(shortcode: "wave", body: "Wave", imageURL: #require(URL(string: "mxc://server/emoji")))
        let html = try #require(NitroCaptionEmoji.formattedHTML("**Hello** :wave: `:wave:`", emojis: [emoji]))
        #expect(html.contains("<strong>Hello</strong>"))
        #expect(html.contains("data-mx-emoticon"))
        #expect(html.contains("<code>:wave:</code>"))
    }
    
    @Test("Autocomplete replaces the full UTF-16 prefix and preserves surrounding text")
    func insertion() throws {
        let emoji = NitroComposerEmoji(label: "Fire", unicode: "🔥", keywords: [], shortcodes: ["fire"])
        let suggestion = SuggestionItem(suggestionType: .emoji(emoji), range: NSRange(location: 3, length: 3), rawSuggestionText: "fi")
        let (text, selection) = try #require(NitroCaptionEmoji.inserting(suggestion, into: NSAttributedString(string: "😀 :fi tail")))
        #expect(text.string == "😀 🔥 tail")
        #expect(selection == NSRange(location: 5, length: 0))
    }
    
    @Test("Stale suggestions do not overwrite newer caption text")
    func staleSuggestion() {
        let emoji = NitroComposerEmoji(label: "Fire", unicode: "🔥", keywords: [], shortcodes: ["fire"])
        let suggestion = SuggestionItem(suggestionType: .emoji(emoji), range: NSRange(location: 0, length: 3), rawSuggestionText: "fi")
        #expect(NitroCaptionEmoji.inserting(suggestion, into: NSAttributedString(string: ":fa")) == nil)
    }
}
