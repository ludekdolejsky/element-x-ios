//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

nonisolated struct CustomEmoji: Equatable, Sendable {
    let shortcode: String
    let body: String
    let imageURL: URL
}

/// A composer completion, independent of the upstream picker presentation model.
struct NitroComposerEmoji: Equatable, Identifiable {
    let label: String
    let unicode: String
    let keywords: [String]
    let shortcodes: [String]
    let customEmoji: CustomEmoji?
    
    var id: String {
        customEmoji.map { "\($0.imageURL.absoluteString)#\($0.shortcode)" } ?? unicode
    }
    
    var reactionKey: String {
        customEmoji?.imageURL.absoluteString ?? unicode
    }
    
    init(label: String, unicode: String, keywords: [String], shortcodes: [String], customEmoji: CustomEmoji? = nil) {
        self.label = label
        self.unicode = unicode
        self.keywords = keywords
        self.shortcodes = shortcodes
        self.customEmoji = customEmoji
    }
    
    init(_ emoji: EmojiItem) {
        self.init(label: emoji.label, unicode: emoji.unicode, keywords: emoji.keywords, shortcodes: emoji.shortcodes)
    }
    
    init(customEmoji: CustomEmoji) {
        self.init(label: customEmoji.body, unicode: ":\(customEmoji.shortcode):", keywords: [],
                  shortcodes: [customEmoji.shortcode], customEmoji: customEmoji)
    }
}
