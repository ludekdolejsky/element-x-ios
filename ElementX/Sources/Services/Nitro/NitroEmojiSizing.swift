// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

import SwiftSoup
import SwiftUI

nonisolated enum NitroEmojiSizing {
    static func containsOnlyEmoji(html: String?) -> Bool {
        guard let html, html.contains("data-mx-emoticon"),
              let body = try? SwiftSoup.parseBodyFragment(html).body() else { return false }
        do {
            try body.select("mx-reply").remove()
            var hasCustom = false
            for element in try body.getAllElements() where element !== body {
                if element.tagName() == "img", element.hasAttr("data-mx-emoticon"),
                   let url = try URL(string: element.attr("src")), url.scheme == "mxc", url.host != nil {
                    hasCustom = true
                    try element.before("😀")
                    try element.remove()
                } else if !["p", "br", "span"].contains(element.tagName()) || element.hasAttr("data-mx-spoiler") || element.hasAttr("data-mx-maths") {
                    return false
                }
            }
            let text = try body.text().filter { !$0.isWhitespace && $0 != "\u{200B}" }
            return hasCustom && !text.isEmpty && text.allSatisfy { character in
                let scalars = character.unicodeScalars
                return scalars.contains { $0.properties.isEmojiPresentation } ||
                    (scalars.contains { $0.value == 0xFE0F || $0.value == 0x20E3 } && scalars.contains { $0.properties.isEmoji })
            }
        } catch { return false }
    }
}
