//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// A bounded, memory-only Matrix attachment offered to the room's Sketchbook.
final class NitroSketchImport: CustomStringConvertible {
    static let action = "com.nitrovery.sketch.import"
    private let identifier = UUID().uuidString
    private let data: Data
    private let filename: String
    private var acknowledged = false
    var description: String {
        "NitroSketchImport"
    }
    
    init() {
        data = Data()
        filename = ""
    }
    
    init(data: Data) throws {
        guard !data.isEmpty, data.count <= NitroSketchLimits.sceneBytes else { throw Failure.invalid }
        if data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) {
            // The web editor decodes and validates the embedded scene before confirmation.
            guard data.count <= NitroSketchLimits.pngBytes,
                  data.range(of: Data("application/vnd.excalidraw+json".utf8)) != nil else { throw Failure.invalid }
            filename = "drawing.png"
        } else {
            guard data.count <= NitroSketchLimits.sceneBytes,
                  let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["type"] as? String == "excalidraw",
                  let elements = object["elements"] as? [[String: Any]], elements.count <= 5000 else { throw Failure.invalid }
            filename = "drawing.excalidraw"
        }
        self.data = data
    }
    
    static func attachment(for item: EventBasedMessageTimelineItemProtocol) -> (source: MediaSourceProxy, filename: String)? {
        switch item.contentType {
        case .image(let content) where content.filename.lowercased().hasSuffix(".png") || content.contentType?.preferredMIMEType == "image/png":
            guard content.imageInfo.fileSize.map({ $0 <= NitroSketchLimits.pngBytes }) ?? true else { return nil }
            return (content.source, content.filename)
        case .file(let content) where content.filename.lowercased().hasSuffix(".excalidraw") || content.filename.lowercased().hasSuffix(".png"):
            let maximumBytes = content.filename.lowercased().hasSuffix(".excalidraw") ? NitroSketchLimits.sceneBytes : NitroSketchLimits.pngBytes
            guard let source = content.source, content.fileSize.map({ $0 <= maximumBytes }) ?? true else { return nil }
            return (source, content.filename)
        default:
            return nil
        }
    }
    
    func reply(to message: String) -> String? {
        guard message.utf8.count < 4096,
              var envelope = try? JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any],
              envelope["api"] as? String == "fromWidget",
              envelope["widgetId"] as? String == NitroRoomWidgetAttachmentBridge.widgetID,
              envelope["action"] as? String == Self.action,
              envelope["requestId"] is String, envelope["response"] == nil,
              let payload = envelope["data"] as? [String: Any] else { return nil }
        var response: [String: Any] = ["status": "empty"]
        if !acknowledged, payload["operation"] as? String == "read",
           let offset = payload["offset"] as? Int, offset >= 0, offset < data.count,
           payload["id"] as? String == identifier || (offset == 0 && payload["id"] == nil) {
            let end = min(offset + 65536, data.count)
            response = ["status": "ready", "id": identifier, "filename": filename, "bytes": data.count,
                        "base64": data.subdata(in: offset..<end).base64EncodedString()]
        } else if payload["operation"] as? String == "ack", payload["id"] as? String == identifier {
            acknowledged = true
        }
        envelope["response"] = response
        guard let encoded = try? JSONSerialization.data(withJSONObject: envelope) else { return nil }
        return String(data: encoded, encoding: .utf8)
    }
    
    private enum Failure: Error { case invalid }
}
