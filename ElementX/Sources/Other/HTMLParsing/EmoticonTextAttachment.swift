//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// An inline custom emoticon (`<img data-mx-emoticon>`), drawn as a square image the height of the surrounding text.
/// The view is provided by ``EmoticonAttachmentViewProvider``, registered for `InfoPlistReader.emoticonsUTType` on launch.
final nonisolated class EmoticonTextAttachment: NSTextAttachment {
    private(set) var url: URL!
    private var descender: CGFloat = 0
    private var lineHeight: CGFloat = 0
    
    /// - Parameter fallbackText: The emoticon's alt text (e.g. `:wave:`), read out by VoiceOver.
    convenience init(url: URL, fallbackText: String, font: UIFont) {
        // The type must be declared in the Info.plist, UIKit drops undeclared ones and the view provider is never used.
        self.init(data: Data(url.absoluteString.utf8), ofType: InfoPlistReader.main.emoticonsUTType)
        self.url = url
        accessibilityLabel = fallbackText
        descender = font.descender
        lineHeight = font.lineHeight
    }
    
    override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect, glyphPosition position: CGPoint, characterIndex charIndex: Int) -> CGRect {
        // The renderer can change fonts after parsing (for example for emoji-only messages).
        let textStorage = (textContainer?.textLayoutManager?.textContentManager as? NSTextContentStorage)?.textStorage
            ?? textContainer?.layoutManager?.textStorage
        let font = textStorage.flatMap { storage -> UIFont? in
            guard charIndex >= 0, charIndex < storage.length else { return nil }
            return storage.attribute(.font, at: charIndex, effectiveRange: nil) as? UIFont
        }
        let height = font?.lineHeight ?? lineHeight
        return CGRect(x: 0, y: font?.descender ?? descender, width: height, height: height)
    }
}
