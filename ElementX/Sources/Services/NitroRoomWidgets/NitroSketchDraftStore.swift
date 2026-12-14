//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import CryptoKit
import Foundation

/// Keeps encrypted, room-scoped drafts inside the account's data directory.
actor NitroSketchDraftStore {
    static let action = "com.nitrovery.sketch.draft"
    private let directory: URL
    private let key: SymmetricKey
    
    init(storageDirectory: URL, passphrase: Data) {
        directory = storageDirectory.appendingPathComponent("sketch-drafts", isDirectory: true)
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: passphrase), salt: Data(),
                                     info: Data("nitro-sketch-draft-v1".utf8), outputByteCount: 32)
    }
    
    func load(roomID: String) throws -> String {
        let url = fileURL(roomID)
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let plaintext = try AES.GCM.open(box, using: key, authenticating: Data(roomID.utf8))
        guard plaintext.count <= NitroSketchLimits.sceneBytes, let text = String(data: plaintext, encoding: .utf8) else { throw Failure.invalid }
        return text
    }
    
    func save(_ scene: String, roomID: String) throws {
        let data = Data(scene.utf8)
        guard FileManager.default.fileExists(atPath: directory.deletingLastPathComponent().path),
              data.count <= NitroSketchLimits.sceneBytes,
              let document = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              document["type"] as? String == "excalidraw",
              let elements = document["elements"] as? [[String: Any]], elements.count <= 5000 else { throw Failure.invalid }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let box = try AES.GCM.seal(data, using: key, authenticating: Data(roomID.utf8))
        guard let encrypted = box.combined else { throw Failure.invalid }
        try encrypted.write(to: fileURL(roomID), options: [.atomic, .completeFileProtection])
    }
    
    func handle(_ message: String, roomID: String) -> String? {
        guard message.utf8.count <= NitroSketchLimits.draftMessageBytes,
              var envelope = try? JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any],
              envelope["action"] as? String == Self.action,
              envelope["api"] as? String == "fromWidget", envelope["response"] == nil,
              envelope["widgetId"] as? String == "com.nitrovery.sketchbook",
              let payload = envelope["data"] as? [String: Any] else { return nil }
        do {
            if payload["operation"] as? String == "load" {
                envelope["response"] = try ["status": "ready", "scene": load(roomID: roomID)]
            } else if payload["operation"] as? String == "save", let scene = payload["scene"] as? String {
                try save(scene, roomID: roomID)
                envelope["response"] = ["status": "saved"]
            } else {
                throw Failure.invalid
            }
        } catch { envelope["response"] = ["status": "error"] }
        envelope["data"] = [:] as [String: String]
        guard let data = try? JSONSerialization.data(withJSONObject: envelope) else { return nil }
        return String(data: data, encoding: .utf8)
    }
    
    private func fileURL(_ roomID: String) -> URL {
        let hash = SHA256.hash(data: Data(roomID.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(hash + ".bin")
    }
    
    private enum Failure: Error { case invalid }
}
