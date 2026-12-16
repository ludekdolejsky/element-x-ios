// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

@testable import ElementX
import SwiftUI
import Testing

struct EmoticonTextAttachmentTests {
    @Test("Custom emoji use the current text font after boosting and resetting", arguments: [false, true])
    func changedFont(textKit2: Bool) throws {
        let font = UIFont.systemFont(ofSize: 17)
        let attachment = try EmoticonTextAttachment(url: #require(URL(string: "mxc://server/emoji")), fallbackText: ":wave:", font: font)
        let storage = NSTextStorage(string: "🔥 ")
        storage.append(NSAttributedString(attachment: attachment))
        let range = NSRange(location: 0, length: storage.length)
        storage.addAttribute(.font, value: font, range: range)
        let container = NSTextContainer(size: CGSize(width: 300, height: 300))
        let contentStorage = NSTextContentStorage()
        let textLayoutManager = NSTextLayoutManager()
        let layoutManager = NSLayoutManager()
        if textKit2 {
            contentStorage.textStorage = storage
            contentStorage.addTextLayoutManager(textLayoutManager)
            textLayoutManager.textContainer = container
        } else {
            storage.addLayoutManager(layoutManager)
            layoutManager.addTextContainer(container)
        }
        func bounds() -> CGRect {
            attachment.attachmentBounds(for: container, proposedLineFragment: .zero, glyphPosition: .zero, characterIndex: storage.length - 1)
        }
        #expect(bounds().height == font.lineHeight)
        let boosted = UIFont.systemFont(ofSize: 48)
        storage.addAttribute(.font, value: boosted, range: range)
        #expect(bounds() == CGRect(x: 0, y: boosted.descender, width: boosted.lineHeight, height: boosted.lineHeight))
        #expect(attachment.url.absoluteString == "mxc://server/emoji")
        #expect(attachment.accessibilityLabel == ":wave:")
        storage.addAttribute(.font, value: font, range: range)
        #expect(bounds().height == font.lineHeight)
    }
    
    @Test("An attachment without text storage retains its original font metrics")
    func missingStorage() throws {
        let font = UIFont.systemFont(ofSize: 17)
        let attachment = try EmoticonTextAttachment(url: #require(URL(string: "mxc://server/emoji")), fallbackText: ":wave:", font: font)
        let bounds = attachment.attachmentBounds(for: nil, proposedLineFragment: .zero, glyphPosition: .zero, characterIndex: 0)
        #expect(bounds == CGRect(x: 0, y: font.descender, width: font.lineHeight, height: font.lineHeight))
    }
}
