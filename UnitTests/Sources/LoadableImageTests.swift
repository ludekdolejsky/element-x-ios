//
// Copyright 2026 Element Creations Ltd.
// Copyright 2026 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import ImageIO
import SwiftUI
import Testing

struct LoadableImageTests {
    @Test("Animation-enabled images bypass cached static previews regardless of MIME metadata", arguments: [nil, "image/gif", "image/png", "image/webp"] as [String?])
    func cachedAnimation(mimeType: String?) async throws {
        let animatedGIF = try #require(Data(base64Encoded: "R0lGODlhAgACAPAAAP8AAAAAACH5BAAKAAAAIf8LTkVUU0NBUEUyLjADAQAAACwAAAAAAgACAAACAoRRACH5BAAKAAAALAAAAAACAAIAgAAA/wAAAAIChFEAOw=="))
        let imageSource = try #require(CGImageSourceCreateWithData(animatedGIF as CFData, nil))
        #expect(CGImageSourceGetCount(imageSource) == 2)
        
        let mediaProvider = MediaProviderMock(.init())
        let cachedPreview = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { _ in }
        mediaProvider.imageFromSourceSizeClosure = { _, _ in cachedPreview }
        mediaProvider.loadImageDataFromSourceClosure = { _ in .success(animatedGIF) }
        let mediaSource = try MediaSourceProxy(url: "mxc://example.org/animated-emoji", mimeType: mimeType)
        let loader = LoadableImageContentLoader(mediaSource: mediaSource,
                                                size: CGSize(width: 36, height: 36),
                                                allowsAnimation: true,
                                                mediaProvider: mediaProvider)
        
        #expect(loader.content == nil)
        await loader.load()
        
        #expect(mediaProvider.loadImageDataFromSourceCallsCount == 1)
        #expect(mediaProvider.loadImageRetryingOnReconnectionSizeCallsCount == 0)
        guard case .imageData(let loadedData) = loader.content else {
            Issue.record("Expected original image data for an animation-enabled image")
            return
        }
        #expect(loadedData == animatedGIF)
        let loadedSource = try #require(CGImageSourceCreateWithData(loadedData as CFData, nil))
        #expect(CGImageSourceGetCount(loadedSource) == 2)
    }
}
