//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

/// Byte budgets for editable scenes, image payloads and private widget transfers.
nonisolated enum NitroSketchLimits {
    static let sceneBytes = 10_485_760
    static let pngBytes = 4_194_304
    static let attachmentBytes = sceneBytes + pngBytes
    // JSON string escaping can expand a scene to six times its UTF-8 size.
    static let draftMessageBytes = 6 * sceneBytes + 65_536
}
