//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

final class NitroSketchDraftStoreTests {
    private let root: URL
    
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }
    
    isolated deinit { try? FileManager.default.removeItem(at: root) }
    
    @Test("Large scenes round trip through the widget envelope and encrypted storage")
    func largeDraft() async throws {
        let scene = #"{"type":"excalidraw","elements":[],"padding":""# + String(repeating: "a", count: 3 * 1024 * 1024) + #""}"#
        let store = NitroSketchDraftStore(storageDirectory: root, passphrase: Data([1]))
        #expect(try await store.load(roomID: "room") == "")
        let envelope: [String: Any] = ["api": "fromWidget", "widgetId": "com.nitrovery.sketchbook", "action": NitroSketchDraftStore.action,
                                       "requestId": "large", "data": ["operation": "save", "scene": scene]]
        let request = try #require(String(data: JSONSerialization.data(withJSONObject: envelope), encoding: .utf8))
        let reply = await store.handle(request, roomID: "room")
        #expect(reply?.contains("saved") == true)
        #expect(try await store.load(roomID: "room") == scene)
        await #expect(throws: (any Error).self) {
            try await store.save(String(repeating: "x", count: NitroSketchLimits.sceneBytes + 1), roomID: "room")
        }
        #expect(try await store.load(roomID: "room") == scene)
    }
    
    @Test("A draft survives store recreation without exposing plaintext or leaking into another room")
    func persistence() async throws {
        let scene = #"{"type":"excalidraw","elements":[],"secret":"draft text"}"#
        let store = NitroSketchDraftStore(storageDirectory: root, passphrase: Data([1]))
        #expect(try await store.load(roomID: "room") == "")
        try await store.save(scene, roomID: "room")
        let restored = NitroSketchDraftStore(storageDirectory: root, passphrase: Data([1]))
        #expect(try await restored.load(roomID: "room") == scene)
        #expect(try await restored.load(roomID: "other") == "")
        let files = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("sketch-drafts"), includingPropertiesForKeys: nil)
        #expect(files.count == 1)
        #expect(try Data(contentsOf: files[0]).range(of: Data("draft text".utf8)) == nil)
    }
    
    @Test("A different account key cannot decrypt or overwrite a draft by loading it")
    func accountKey() async throws {
        let scene = #"{"type":"excalidraw","elements":[]}"#
        let store = NitroSketchDraftStore(storageDirectory: root, passphrase: Data([1]))
        try await store.save(scene, roomID: "room")
        let other = NitroSketchDraftStore(storageDirectory: root, passphrase: Data([2]))
        await #expect(throws: (any Error).self) { try await other.load(roomID: "room") }
        #expect(try await store.load(roomID: "room") == scene)
    }
    
    @Test("Rejected drafts preserve the last valid snapshot")
    func invalidSave() async throws {
        let scene = #"{"type":"excalidraw","elements":[]}"#
        let store = NitroSketchDraftStore(storageDirectory: root, passphrase: Data([1]))
        try await store.save(scene, roomID: "room")
        await #expect(throws: (any Error).self) { try await store.save("invalid", roomID: "room") }
        #expect(try await store.load(roomID: "room") == scene)
    }
    
    @Test("Header mode preserves the widget context and returns to a usable split view")
    func panelModes() {
        let panel = NitroRoomWidgetPanelController()
        #expect(panel.layout == .full)
        panel.setLayout(.strip)
        #expect(panel.height(availableHeight: 700) == 44)
        panel.setLayout(.half)
        #expect(panel.height(availableHeight: 700) == 350)
        panel.setLayout(.full)
        #expect(panel.height(availableHeight: 700) == 700)
        panel.setLayout(.strip)
        #expect(panel.height(availableHeight: 20) == 20)
    }
}
