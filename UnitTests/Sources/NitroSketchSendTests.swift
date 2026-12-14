//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing

final class NitroSketchSendTests {
    private let directory: URL
    
    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }
    
    isolated deinit { try? FileManager.default.removeItem(at: directory) }
    
    @Test("Only a fully successful send applies the requested layout", arguments: ["sent", "failure", "partial", "cancel"])
    func completion(outcome: String) async throws {
        let url = directory.appendingPathComponent("drawing.png")
        try UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).pngData { _ in }.write(to: url)
        let sender = TimelineProxyMock(.init())
        var sends = 0
        sender.sendImageUrlThumbnailURLImageInfoCaptionRequestHandleClosure = { _, _, _, _, _ in
            sends += 1
            if outcome == "failure" || (outcome == "partial" && sends == 2) {
                return .failure(.sdkError(NSError(domain: "test", code: 1)))
            }
            return .success(())
        }
        let client = ClientProxyMock(.init())
        client.underlyingMaxMediaUploadSize = .success(10_000_000)
        var completions = 0
        let model = MediaUploadPreviewScreenViewModel(mediaURLs: outcome == "partial" ? [url, url] : [url], caption: nil,
                                                      title: nil, shouldShowCaptionWarning: false, galleryEnabled: false,
                                                      mediaUploadingPreprocessor: MediaUploadingPreprocessor(userSettings: .mock(), preservesSketchPNG: true),
                                                      mediaSenders: [sender], clientProxy: client,
                                                      userIndicatorController: UserIndicatorControllerMock()) { completions += 1 }
        defer { model.stopProcessing() }
        #expect(completions == 0)
        #expect(sends == 0)
        let dismissed = deferFulfillment(model.actions) { _ in true }
        model.context.send(viewAction: outcome == "cancel" ? .cancel : .send)
        try await dismissed.fulfill()
        #expect(completions == (outcome == "sent" ? 1 : 0))
        #expect(sends == (outcome == "cancel" ? 0 : outcome == "partial" ? 2 : 1))
    }
}
