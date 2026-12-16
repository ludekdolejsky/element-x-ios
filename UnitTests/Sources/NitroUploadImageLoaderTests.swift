// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

@testable import ElementX
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers

struct NitroUploadImageLoaderTests {
    @Test("The preview downsamples a local photo without cropping its aspect ratio")
    func localPhoto() throws {
        let url = try #require(Bundle.main.url(forResource: "landscape_test_image", withExtension: "jpg"))
        let image = try #require(NitroUploadImageLoader.load(url))
        #expect(image.size.width > image.size.height)
        #expect(max(image.size.width, image.size.height) <= 2048)
    }
    
    @Test("Missing and remote images fall back to QuickLook", arguments: ["file:///nonexistent/nitro-preview.png", "https://example.com/image.jpg"])
    func unavailableImage(value: String) throws {
        let url = try #require(URL(string: value))
        #expect(NitroUploadImageLoader.load(url) == nil)
    }
    
    @Test("Animated images fall back instead of becoming a static thumbnail")
    func animatedImage() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("gif")
        defer { try? FileManager.default.removeItem(at: url) }
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, 2, nil))
        let image = try #require(UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }.cgImage)
        CGImageDestinationAddImage(destination, image, nil)
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        #expect(NitroUploadImageLoader.load(url) == nil)
    }
}
