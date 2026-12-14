//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import ImageIO

/// Receives one bounded PNG transfer for the current trusted widget document.
final class NitroRoomWidgetAttachmentBridge {
    static let action = "com.nitrovery.sketch.attach"
    static let widgetID = "com.nitrovery.sketchbook"
    private var transferID: String?
    private var expectedBytes = 0
    private var pngBytes = 0
    private var bytes = Data()
    private var caption = ""
    private var afterSend: AfterSend = .keep
    private var nextIndex = 0
    private var started = Date.distantPast
    
    struct Attachment {
        let png: Data
        let caption: String
        var scene: Data?
        var afterSend: AfterSend = .keep
    }
    
    enum AfterSend: String {
        case half
        case close
        case keep
    }
    
    struct Reply {
        let message: String
        let attachment: Attachment?
        
        func responding(opened: Bool) -> String {
            guard var object = try? JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any] else { return message }
            object["response"] = ["status": opened ? "preview" : "rejected"]
            guard let data = try? JSONSerialization.data(withJSONObject: object),
                  let result = String(data: data, encoding: .utf8) else { return message }
            return result
        }
    }
    
    func reset() {
        transferID = nil
        bytes = Data()
        caption = ""
        afterSend = .keep
        expectedBytes = 0
        pngBytes = 0
        nextIndex = 0
    }
    
    func receive(_ message: String, now: Date = Date()) -> Reply? {
        guard message.utf8.count <= 100_000,
              let data = message.data(using: .utf8),
              var envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              envelope["api"] as? String == "fromWidget",
              envelope["widgetId"] as? String == Self.widgetID,
              envelope["action"] as? String == Self.action,
              envelope["response"] == nil,
              envelope["requestId"] is String,
              let payload = envelope["data"] as? [String: Any] else { return nil }
        if now.timeIntervalSince(started) > 30 {
            reset()
        }
        var attachment: Attachment?
        var status = "accepted"
        do {
            switch payload["phase"] as? String {
            case "probe":
                status = "ready"
            case "begin":
                reset()
                guard let id = payload["id"] as? String, UUID(uuidString: id) != nil,
                      let count = payload["bytes"] as? Int, (1...NitroSketchLimits.attachmentBytes).contains(count),
                      let text = payload["caption"] as? String, text.count <= 8000 else { throw Failure.invalid }
                let imageCount = payload["pngBytes"] as? Int ?? count
                guard (1...NitroSketchLimits.pngBytes).contains(imageCount), imageCount <= count,
                      count - imageCount <= NitroSketchLimits.sceneBytes else { throw Failure.invalid }
                transferID = id
                expectedBytes = count
                pngBytes = imageCount
                caption = text
                afterSend = try postSendAction(payload)
                started = now
            case "chunk":
                guard transferID != nil, payload["id"] as? String == transferID,
                      payload["index"] as? Int == nextIndex,
                      let encoded = payload["base64"] as? String, encoded.utf8.count <= 87384,
                      let chunk = Data(base64Encoded: encoded), !chunk.isEmpty, chunk.count <= 65536,
                      bytes.count + chunk.count <= expectedBytes else { throw Failure.invalid }
                bytes.append(chunk)
                nextIndex += 1
            case "finish":
                guard transferID != nil, payload["id"] as? String == transferID, bytes.count == expectedBytes else { throw Failure.invalid }
                let image = bytes.prefix(pngBytes)
                let scene = bytes.count > pngBytes ? Data(bytes.dropFirst(pngBytes)) : nil
                try validateScene(scene)
                guard let source = CGImageSourceCreateWithData(image as CFData, nil),
                      CGImageSourceGetType(source) as String? == "public.png",
                      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let width = properties[kCGImagePropertyPixelWidth] as? Int,
                      let height = properties[kCGImagePropertyPixelHeight] as? Int,
                      (1...2048).contains(width), (1...2048).contains(height),
                      CGImageSourceCreateImageAtIndex(source, 0, nil) != nil else { throw Failure.invalid }
                attachment = Attachment(png: Data(image), caption: caption, scene: scene, afterSend: afterSend)
                reset()
                status = "prepared"
            default:
                throw Failure.invalid
            }
        } catch {
            reset()
            status = "rejected"
        }
        envelope["response"] = ["status": status]
        if status == "ready" {
            envelope["response"] = ["status": status, "editableScene": true]
        }
        guard let response = try? JSONSerialization.data(withJSONObject: envelope),
              let text = String(data: response, encoding: .utf8) else { return nil }
        return Reply(message: text, attachment: attachment)
    }
    
    private func postSendAction(_ payload: [String: Any]) throws -> AfterSend {
        guard let value = payload["afterSend"] else { return .keep }
        guard let raw = value as? String, let action = AfterSend(rawValue: raw) else { throw Failure.invalid }
        return action
    }
    
    private func validateScene(_ scene: Data?) throws {
        guard let scene else { return }
        guard let document = try? JSONSerialization.jsonObject(with: scene) as? [String: Any],
              document["type"] as? String == "excalidraw",
              let elements = document["elements"] as? [[String: Any]], elements.count <= 5000 else { throw Failure.invalid }
    }
    
    private enum Failure: Error {
        case invalid
    }
}
