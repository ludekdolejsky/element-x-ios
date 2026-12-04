//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Maps system Pencil preferences to Sketchbook tool commands.
enum NitroSketchPencilAction {
    static func script(for preference: UIPencilPreferredAction) -> String? {
        let action: String
        switch preference {
        case .switchEraser: action = "toggle-eraser"
        case .switchPrevious: action = "previous-tool"
        case .showColorPalette: action = "show-palette"
        default: return nil
        }
        return "window.postMessage({type:'nitro-sketch-pencil',action:'\(action)'},location.origin);"
    }
}
