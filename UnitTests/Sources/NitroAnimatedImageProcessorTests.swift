//
// Copyright 2026 Element Creations Ltd.
// Copyright 2026 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import ImageIO
import Kingfisher
import SwiftUI
import Testing

struct NitroAnimatedImageProcessorTests {
    @Test("Real APNG and WebP data retain distinct frames and animation timing", arguments: ["apng", "webp"])
    func animatedFormats(fileExtension: String) throws {
        let url = try #require(Bundle.main.url(forResource: "test_animated_image", withExtension: fileExtension))
        let data = try Data(contentsOf: url)
        let options = KingfisherParsedOptionsInfo(nil)
        let defaultImage = try #require(DefaultImageProcessor.default.process(item: .data(data), options: options))
        #expect(defaultImage.kf.frameSource == nil)
        
        let image = try #require(NitroAnimatedImageProcessor().process(item: .data(data), options: options))
        let source = try #require(image.kf.frameSource)
        #expect(source.frameCount > 1)
        let cachedData = try #require(NitroAnimatedImageProcessor().data(with: image, original: data))
        #expect(cachedData == data)
        let restored = try #require(NitroAnimatedImageProcessor().image(with: cachedData, options: options))
        #expect(restored.kf.frameSource?.frameCount == source.frameCount)
        let first = try #require(source.frame(at: 0))
        let last = try #require(source.frame(at: source.frameCount - 1))
        #expect(first.dataProvider?.data != last.dataProvider?.data)
        for index in 0..<source.frameCount {
            #expect(source.duration(at: index).isFinite)
            #expect(source.duration(at: index) > 0)
        }
        let copy = source.copy()
        #expect(copy.frameCount == source.frameCount)
        let thumbnail = try #require(copy.frame(at: 0, maxSize: CGSize(width: 24, height: 24)))
        #expect(max(thumbnail.width, thumbnail.height) <= 24)
    }
    
    @Test("GIF and static PNG retain Kingfisher's default decoding", arguments: ["gif", "png"])
    func defaultFormats(fileExtension: String) throws {
        let name = fileExtension == "gif" ? "test_animated_image" : "test_image"
        let url = try #require(Bundle.main.url(forResource: name, withExtension: fileExtension))
        let data = try Data(contentsOf: url)
        let options = KingfisherParsedOptionsInfo(nil)
        let image = try #require(NitroAnimatedImageProcessor().process(item: .data(data), options: options))
        #expect((image.kf.frameSource != nil) == (fileExtension == "gif"))
    }
}
