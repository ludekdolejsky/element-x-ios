//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

final class NitroRoomWidgetAttachmentPreviewTests {
    private let root: URL
    
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    }
    
    isolated deinit { try? FileManager.default.removeItem(at: root) }
    
    @Test("Both files live until the native preview is dismissed and are removed together")
    func editableFiles() throws {
        let scene = Data(#"{"type":"excalidraw","elements":[]}"#.utf8)
        let preview = try NitroRoomWidgetAttachmentPreview(attachment: .init(png: Data([1]), caption: "", scene: scene), temporaryDirectory: root) { _ in }
        #expect(preview.mediaURLs.count == 2)
        #expect(try Data(contentsOf: preview.mediaURLs[1]) == scene)
        preview.cleanup()
        #expect(preview.mediaURLs.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
    }
    
    @Test("The preview owns its file until dismissal and acknowledges presentation once")
    func presented() throws {
        var responses = [Bool]()
        let preview = try NitroRoomWidgetAttachmentPreview(attachment: .init(png: Data([1, 2]), caption: "caption"), temporaryDirectory: root) { responses.append($0) }
        #expect(responses.isEmpty)
        #expect(try Data(contentsOf: preview.url) == Data([1, 2]))
        preview.complete(opened: true)
        preview.complete(opened: false)
        #expect(responses == [true])
        #expect(FileManager.default.fileExists(atPath: preview.url.path))
        preview.cleanup()
        #expect(!FileManager.default.fileExists(atPath: preview.url.path))
    }
    
    @Test("An unpresented request rejects the handoff and removes its file on release")
    func abandoned() throws {
        var responses = [Bool]()
        var preview: NitroRoomWidgetAttachmentPreview? = try .init(attachment: .init(png: Data([1]), caption: ""), temporaryDirectory: root) { responses.append($0) }
        let url = try #require(preview?.url)
        #expect(responses.isEmpty)
        preview = nil
        #expect(responses == [false])
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
    
    @Test("File preparation failure never acknowledges presentation or leaves partial data")
    func failedPreparation() throws {
        var responses = [Bool]()
        #expect(throws: (any Error).self) {
            try NitroRoomWidgetAttachmentPreview(attachment: .init(png: Data([1]), caption: ""), temporaryDirectory: root.appendingPathComponent("missing")) { responses.append($0) }
        }
        #expect(responses.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).isEmpty)
    }
}
