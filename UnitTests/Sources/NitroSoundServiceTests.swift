// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

@testable import ElementX
import SwiftUI
import Testing

struct NitroSoundServiceTests {
    @Test("The shared catalog schema decodes without exposing message content")
    func catalog() throws {
        let data = try catalogData()
        let result = try NitroSoundService.decodeCatalog(data)
        #expect(result.title == "Pack")
        #expect(result.clips.count == 1)
        #expect(result.clips.first?.waveform.count == 64)
    }
    
    @Test("Unsupported catalog versions and invalid clip sizes are rejected")
    func invalidCatalog() throws {
        let unsupported = try catalogData(version: 2)
        let oversized = try catalogData(size: 4 * 1024 * 1024)
        #expect(throws: NitroSoundError.self) { try NitroSoundService.decodeCatalog(unsupported) }
        #expect(throws: NitroSoundError.self) { try NitroSoundService.decodeCatalog(oversized) }
    }
    
    @Test("Downloaded bytes must match both the catalog size and hash")
    func integrity() throws {
        let clip = try #require(NitroSoundService.decodeCatalog(catalogData()).clips.first)
        let payload = Data("abc".utf8)
        #expect(try NitroSoundService.verified(payload, for: clip) == payload)
        #expect(throws: NitroSoundError.self) { try NitroSoundService.verified(Data("abd".utf8), for: clip) }
        #expect(throws: NitroSoundError.self) { try NitroSoundService.verified(Data("ab".utf8), for: clip) }
    }
    
    @Test("Only public Artifactory sound URLs are accepted")
    func artifactURL() throws {
        #expect(try NitroSoundService.isAllowed(#require(URL(string: "https://pub-artifacts.nitrovery.com/artifacts/id/hash-sound.ogg"))))
    }
    
    @Test("Untrusted and credential-bearing URLs are rejected", arguments: [
        "http://pub-artifacts.nitrovery.com/artifacts/id/sound.ogg",
        "https://example.com/artifacts/id/sound.ogg",
        "https://pub-artifacts.nitrovery.com/private/sound.ogg",
        "https://user:password@pub-artifacts.nitrovery.com/artifacts/id/sound.ogg",
        "https://pub-artifacts.nitrovery.com/artifacts/id/sound.ogg?token=private",
        "https://pub-artifacts.nitrovery.com:444/artifacts/id/sound.ogg"
    ])
    func untrustedURL(value: String) throws {
        #expect(try !NitroSoundService.isAllowed(#require(URL(string: value))))
    }
    
    private func catalogData(version: Int = 1, size: Int = 3) throws -> Data {
        let clip: [String: Any] = [
            "id": "sound", "title": "Sound", "url": "https://pub-artifacts.nitrovery.com/artifacts/id/sound.ogg",
            "duration": 1000, "size": size, "sha256": "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            "waveform": Array(repeating: 0, count: 64)
        ]
        let catalog: [String: Any] = ["schema_version": version, "title": "Pack", "clips": [clip]]
        return try JSONSerialization.data(withJSONObject: catalog)
    }
}
