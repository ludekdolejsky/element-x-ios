//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Owns the export until the native preview is dismissed, including its upload.
final class NitroRoomWidgetAttachmentPreview: CustomStringConvertible {
    let url: URL
    let mediaURLs: [URL]
    let caption: String
    let afterSend: NitroRoomWidgetAttachmentBridge.AfterSend
    private let directory: URL
    private var completion: ((Bool) -> Void)?
    var description: String {
        "NitroRoomWidgetAttachmentPreview"
    }
    
    init(attachment: NitroRoomWidgetAttachmentBridge.Attachment,
         temporaryDirectory: URL = FileManager.default.temporaryDirectory,
         completion: @escaping (Bool) -> Void) throws {
        directory = temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        url = directory.appendingPathComponent("sketch.png")
        let sceneURL = directory.appendingPathComponent("sketch.excalidraw")
        mediaURLs = attachment.scene == nil ? [url] : [url, sceneURL]
        caption = attachment.caption
        afterSend = attachment.afterSend
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        do {
            try attachment.png.write(to: url, options: [.atomic, .completeFileProtection])
            try attachment.scene?.write(to: sceneURL, options: [.atomic, .completeFileProtection])
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        self.completion = completion
    }
    
    isolated deinit {
        complete(opened: false)
        cleanup()
    }
    
    func complete(opened: Bool) {
        let callback = completion
        completion = nil
        callback?(opened)
    }
    
    func cleanup() {
        try? FileManager.default.removeItem(at: directory)
    }
}
