//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct NitroMathPreview: PreviewProvider, TestablePreview {
    static var previews: some View {
        let builder = AttributedStringBuilder(mentionBuilder: MentionBuilder(), permalinkBuilder: .mock)
        let html = #"""
        <p>Inline: <span data-mx-maths="x^2+y^2=z^2">x² + y² = z²</span></p>
        <div data-mx-maths="\int_0^1 x^2\,dx=\frac{1}{3}">Integral of x squared from 0 to 1 = 1/3</div>
        <p>Unsupported: <span data-mx-maths="\invalidcommand">raw fallback</span></p>
        """#
        FormattedBodyText(attributedString: builder.fromHTML(html) ?? AttributedString(html))
            .padding()
            .previewDisplayName("Inline, block and fallback")
    }
}
