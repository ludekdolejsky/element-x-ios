//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing

struct NitroRoomWidgetAttachmentBridgeTests {
    @Test("The selected post-send layout survives the transfer", arguments: ["half", "close", "keep"])
    func afterSend(value: String) throws {
        let bridge = NitroRoomWidgetAttachmentBridge()
        let id = UUID().uuidString
        let png = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { _ in }
        #expect(try status(bridge.receive(message(["phase": "begin", "id": id, "bytes": png.count, "caption": "", "afterSend": value]))) == "accepted")
        _ = try bridge.receive(message(["phase": "chunk", "id": id, "index": 0, "base64": png.base64EncodedString()]))
        let reply = try #require(bridge.receive(message(["phase": "finish", "id": id])))
        #expect(reply.attachment?.afterSend.rawValue == value)
        #expect(reply.attachment?.png == png)
    }
    
    @Test("Invalid layout requests are rejected rather than performing native actions")
    func invalidAfterSend() throws {
        let bridge = NitroRoomWidgetAttachmentBridge()
        #expect(try status(bridge.receive(message(["phase": "begin", "id": UUID().uuidString, "bytes": 1,
                                                   "caption": "", "afterSend": "other-room"]))) == "rejected")
    }
    
    @Test("The PNG and editable source are validated and delivered together")
    func editableSource() throws {
        let bridge = NitroRoomWidgetAttachmentBridge()
        let id = UUID().uuidString
        let png = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { _ in }
        let scene = Data(#"{"type":"excalidraw","elements":[],"files":{}}"#.utf8)
        let combined = png + scene
        _ = try bridge.receive(message(["phase": "begin", "id": id, "bytes": combined.count, "pngBytes": png.count, "caption": ""]))
        _ = try bridge.receive(message(["phase": "chunk", "id": id, "index": 0, "base64": combined.base64EncodedString()]))
        let reply = try #require(bridge.receive(message(["phase": "finish", "id": id])))
        #expect(reply.attachment?.png == png)
        #expect(reply.attachment?.scene == scene)
    }
    
    @Test("A complete PNG transfer preserves the caption and cannot be finished twice")
    func completeTransfer() throws {
        let bridge = NitroRoomWidgetAttachmentBridge()
        let id = UUID().uuidString
        let png = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { _ in }
        #expect(try status(bridge.receive(message(["phase": "probe"]))) == "ready")
        #expect(try status(bridge.receive(message(["phase": "begin", "id": id, "bytes": png.count, "caption": "Question"]))) == "accepted")
        #expect(try status(bridge.receive(message(["phase": "chunk", "id": id, "index": 0, "base64": png.base64EncodedString()]))) == "accepted")
        let reply = try #require(bridge.receive(message(["phase": "finish", "id": id])))
        #expect(reply.attachment?.png == png)
        #expect(reply.attachment?.caption == "Question")
        #expect(reply.attachment?.afterSend == .keep)
        #expect(try status(bridge.receive(message(["phase": "finish", "id": id]))) == "rejected")
    }
    
    @Test("Invalid ordering, reset and timeout reject a partial transfer")
    func partialTransfer() throws {
        let bridge = NitroRoomWidgetAttachmentBridge()
        let id = UUID().uuidString
        let now = Date()
        let begin = try message(["phase": "begin", "id": id, "bytes": 4, "caption": ""])
        let chunk = try message(["phase": "chunk", "id": id, "index": 0, "base64": "AAAAAA=="])
        #expect(try status(bridge.receive(chunk)) == "rejected")
        #expect(try status(bridge.receive(begin, now: now)) == "accepted")
        #expect(try status(bridge.receive(chunk, now: now.addingTimeInterval(31))) == "rejected")
        _ = bridge.receive(begin)
        bridge.reset()
        #expect(try status(bridge.receive(chunk)) == "rejected")
    }
    
    @Test("Oversized data and non-PNG bytes never become attachments")
    func invalidPayload() throws {
        let bridge = NitroRoomWidgetAttachmentBridge()
        let id = UUID().uuidString
        #expect(try status(bridge.receive(message(["phase": "begin", "id": id, "bytes": 4_194_305, "caption": ""]))) == "rejected")
        _ = try bridge.receive(message(["phase": "begin", "id": id, "bytes": 4, "caption": ""]))
        _ = try bridge.receive(message(["phase": "chunk", "id": id, "index": 0, "base64": "AAAAAA=="]))
        let reply = try #require(bridge.receive(message(["phase": "finish", "id": id])))
        #expect(reply.attachment == nil)
        #expect(try status(reply) == "rejected")
    }
    
    @Test("Only the dedicated sketchbook action and widget are accepted")
    func unrelatedWidget() throws {
        let bridge = NitroRoomWidgetAttachmentBridge()
        let probe = try message(["phase": "probe"])
        #expect(bridge.receive(probe.replacingOccurrences(of: "com.nitrovery.sketchbook", with: "other")) == nil)
        #expect(bridge.receive(probe.replacingOccurrences(of: "fromWidget", with: "toWidget")) == nil)
    }
    
    private func message(_ payload: [String: Any]) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: ["api": "fromWidget", "widgetId": "com.nitrovery.sketchbook",
                                                               "action": NitroRoomWidgetAttachmentBridge.action,
                                                               "requestId": UUID().uuidString, "data": payload])
        return try #require(String(data: data, encoding: .utf8))
    }
    
    private func status(_ reply: NitroRoomWidgetAttachmentBridge.Reply?) throws -> String {
        let reply = try #require(reply)
        let envelope = try JSONSerialization.jsonObject(with: Data(reply.message.utf8)) as? [String: Any]
        return try #require((envelope?["response"] as? [String: Any])?["status"] as? String)
    }
}
