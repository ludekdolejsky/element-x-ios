// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

@testable import ElementX
import Testing

struct NitroEmojiSizingTests {
    @Test("Custom and Unicode emoji-only messages are boosted", arguments: [
        "<img data-mx-emoticon src='mxc://server/emoji' alt=':test:'>",
        "<p>🔥 <img data-mx-emoticon src='mxc://server/emoji'> ❤️</p>",
        "<mx-reply><blockquote>Old text</blockquote></mx-reply><img data-mx-emoticon src='mxc://server/emoji'>"
    ])
    func emojiOnly(html: String) {
        #expect(NitroEmojiSizing.containsOnlyEmoji(html: html))
    }
    
    @Test("Text, links, code, spoilers and ordinary images are not boosted", arguments: [
        "text <img data-mx-emoticon src='mxc://server/emoji'>",
        "1 <img data-mx-emoticon src='mxc://server/emoji'>",
        "<a href='https://example.com'><img data-mx-emoticon src='mxc://server/emoji'></a>",
        "<code><img data-mx-emoticon src='mxc://server/emoji'></code>",
        "<span data-mx-spoiler><img data-mx-emoticon src='mxc://server/emoji'></span>",
        "<img src='mxc://server/emoji'>", "<img data-mx-emoticon src='https://example.com/image'>"
    ])
    func ordinaryContent(html: String) {
        #expect(!NitroEmojiSizing.containsOnlyEmoji(html: html))
    }
}
