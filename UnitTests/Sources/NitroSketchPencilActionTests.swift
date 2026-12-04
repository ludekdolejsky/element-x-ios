//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing

struct NitroSketchPencilActionTests {
    @Test
    func respectsSystemPreference() {
        #expect(NitroSketchPencilAction.script(for: .ignore) == nil)
        #expect(NitroSketchPencilAction.script(for: .switchEraser)?.contains("toggle-eraser") == true)
        #expect(NitroSketchPencilAction.script(for: .switchPrevious)?.contains("previous-tool") == true)
        #expect(NitroSketchPencilAction.script(for: .showColorPalette)?.contains("show-palette") == true)
    }
}
