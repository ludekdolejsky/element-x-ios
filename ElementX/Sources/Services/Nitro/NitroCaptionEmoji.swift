// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

import Combine
import SwiftUI
import WysiwygComposer

enum NitroCaptionEmoji {
    static func makeCompletionService(roomProxy: JoinedRoomProxyProtocol, emojiProvider: EmojiProviderProtocol) -> CompletionSuggestionService {
        CompletionSuggestionService(roomProxy: roomProxy,
                                    roomListPublisher: Just([RoomSummary]()).eraseToAnyPublisher(),
                                    emojiProvider: emojiProvider)
    }
    
    static func formattedHTML(_ caption: String, emojis: [CustomEmoji]) -> String? {
        guard CustomEmojiMessageContent.containsPotentialShortcode(in: caption) else { return nil }
        let composer = WysiwygComposerViewModel()
        composer.setMarkdownContent(caption)
        let html = NitroMessageCopyFormatter.composerCompatibleHTML(fromMarkdown: caption) ?? composer.content.html
        return CustomEmojiMessageContent.renderingCustomEmojis(in: html, customEmojis: emojis)
    }
    
    static func inserting(_ suggestion: SuggestionItem, into caption: NSAttributedString) -> (NSAttributedString, NSRange)? {
        guard case .emoji(let emoji) = suggestion.suggestionType,
              suggestion.range.location >= 0, suggestion.range.length >= 0,
              suggestion.range.location <= caption.length,
              suggestion.range.length <= caption.length - suggestion.range.location,
              (caption.string as NSString).substring(with: suggestion.range) == ":\(suggestion.rawSuggestionText)" else { return nil }
        let replacement = emoji.customEmoji.map { ":\($0.shortcode):" } ?? emoji.unicode
        let result = NSMutableAttributedString(attributedString: caption)
        result.replaceCharacters(in: suggestion.range, with: replacement)
        return (result, NSRange(location: suggestion.range.location + (replacement as NSString).length, length: 0))
    }
}
