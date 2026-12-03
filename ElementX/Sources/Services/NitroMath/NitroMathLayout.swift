//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Adapts only presentation metadata to the actual bubble width, preserving source and copy text.
enum NitroMathLayout {
    static func promotingWideInline(in text: AttributedString, availableWidth: CGFloat, dark: Bool, scale: CGFloat,
                                    images: [String: NitroMathRenderer.Rendered]? = nil) -> AttributedString {
        guard availableWidth.isFinite, availableWidth > 0 else { return text }
        var result = text
        for run in text.runs {
            guard let expression = run.math, !expression.isBlock,
                  let rendered = NitroMathRenderer.render(expression,
                                                          fontSize: run.uiKit.font?.pointSize ?? UIFont.preferredFont(forTextStyle: .body).pointSize,
                                                          dark: dark,
                                                          scale: scale, images: images),
                  rendered.image.size.width > availableWidth else { continue }
            result[run.range].mathBlock = true
        }
        return result
    }
    
    nonisolated static func detailsContent(_ text: AttributedString) -> AttributedString {
        var result = text
        result[result.startIndex..<result.endIndex].details = nil
        return result
    }
    
    nonisolated static func blockquoteContent(_ text: AttributedString) -> AttributedString {
        var result = text
        result[result.startIndex..<result.endIndex].blockquote = nil
        return result
    }
}
