//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import SwiftSoup

/// A bounded standard Matrix mathematical message, independent of its text fallback.
nonisolated struct NitroMathExpression: Hashable, Sendable {
    // Keep adjacent identical formulas as separate text attachments.
    let id = UUID()
    let latex: String
    let isBlock: Bool
    
    init?(latex: String, isBlock: Bool) {
        guard !latex.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              latex.utf8.count <= 2048 else { return nil }
        var depth = 0
        var escaped = false
        for character in latex {
            if escaped {
                escaped = false; continue
            }
            if character == "\\" {
                escaped = true; continue
            }
            if character == "{" {
                depth += 1
            }
            if character == "}" {
                depth -= 1
            }
            guard depth >= 0, depth <= 32 else { return nil }
        }
        guard depth == 0 else { return nil }
        self.latex = latex
        self.isBlock = isBlock
    }
    
    static func containsMath(_ html: String?) -> Bool {
        guard let html, let document = try? SwiftSoup.parseBodyFragment(html),
              let elements = try? document.select("span[data-mx-maths], div[data-mx-maths]") else { return false }
        return elements.contains { element in
            !element.parents().contains { ["code", "pre"].contains($0.tagName().lowercased()) }
        }
    }
}

enum MathAttribute: AttributedStringKey {
    typealias Value = NitroMathExpression
    static let name = "NitroMathAttribute"
}

enum MathBlockAttribute: AttributedStringKey {
    typealias Value = Bool
    static let name = "NitroMathBlockAttribute"
}
