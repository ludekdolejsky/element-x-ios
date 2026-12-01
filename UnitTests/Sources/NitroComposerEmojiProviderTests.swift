//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct NitroComposerEmojiProviderTests {
    @Test("Composer completions use SDK emoticon packs without changing native categories")
    func imagePacks() async throws {
        let systemCategories = [EmojiCategory(id: "people", emojis: [.init(label: "Smile", unicode: "😀", keywords: [], shortcodes: ["smile"])])]
        let first = try image(shortcode: "party", mediaID: "first")
        let duplicate = try image(shortcode: "party", mediaID: "second")
        let sticker = try image(shortcode: "sticker", mediaID: "sticker")
        let base = ComposerBaseEmojiProvider(configuration: .init(categories: systemCategories))
        let packs = ComposerImagePackProvider(configuration: .init(result: .success([
            .init(id: "room", displayName: "Room", isEmoticonPack: true, isStickerPack: false, images: [first]),
            .init(id: "global", displayName: "Global", isEmoticonPack: true, isStickerPack: false, images: [duplicate]),
            .init(id: "stickers", displayName: "Stickers", isEmoticonPack: false, isStickerPack: true, images: [sticker])
        ])))
        let provider = NitroComposerEmojiProvider(baseProvider: base, imagePackProvider: packs)
        #expect(provider.cachedCustomEmojis().isEmpty)
        #expect(!provider.shouldRetryLoadingCategories())
        
        let custom = await provider.customEmojis()
        
        #expect(custom.map(\.shortcode) == ["party"])
        #expect(custom.first?.imageURL == first.mediaSource.url)
        #expect(provider.cachedCustomEmojis() == custom)
        #expect(await provider.categories(searchString: nil) == systemCategories)
    }
    
    @Test("A failed image-pack refresh preserves completions and requests a retry")
    func failedRefresh() async throws {
        let customImage = try image(shortcode: "party", mediaID: "party")
        let packs = ComposerImagePackProvider(configuration: .init(result: .success([
            .init(id: "room", displayName: nil, isEmoticonPack: true, isStickerPack: false, images: [customImage])
        ])))
        let provider = NitroComposerEmojiProvider(baseProvider: ComposerBaseEmojiProvider(configuration: .init()), imagePackProvider: packs)
        let initial = await provider.customEmojis()
        #expect(initial.count == 1)
        #expect(!provider.shouldRetryLoadingCategories())
        
        packs.result = .failure(.sdkError(ComposerImagePackProvider.Failure.unavailable))
        let refreshed = await provider.customEmojis()
        
        #expect(refreshed == initial)
        #expect(provider.cachedCustomEmojis() == initial)
        #expect(provider.shouldRetryLoadingCategories())
    }
    
    @Test("System and custom emoji usage is forwarded to native local recents")
    func localUsage() {
        let base = ComposerBaseEmojiProvider(configuration: .init())
        let provider = NitroComposerEmojiProvider(baseProvider: base, imagePackProvider: ComposerImagePackProvider(configuration: .init()))
        #expect(base.markedEmojis.isEmpty)
        
        provider.markEmojiAsFrequentlyUsed("mxc://example.org/party")
        provider.markEmojiAsFrequentlyUsed("😀")
        
        #expect(base.markedEmojis == ["mxc://example.org/party", "😀"])
    }
    
    private func image(shortcode: String, mediaID: String) throws -> ImagePack.Image {
        try .init(shortcode: shortcode, body: "Description \(shortcode)",
                  mediaSource: MediaSourceProxy(url: #require(URL(string: "mxc://example.org/\(mediaID)")), mimeType: nil))
    }
}

private final class ComposerBaseEmojiProvider: EmojiProviderProtocol {
    struct Configuration {
        var categories = [EmojiCategory]()
    }
    
    private let configuration: Configuration
    private(set) var markedEmojis = [String]()
    
    init(configuration: Configuration) {
        self.configuration = configuration
    }
    
    func categories(searchString: String?) async -> [EmojiCategory] {
        configuration.categories
    }
    
    func frequentlyUsedSystemEmojis() -> [String] {
        markedEmojis
    }
    
    func markEmojiAsFrequentlyUsed(_ emoji: String) {
        markedEmojis.append(emoji)
    }
}

private final class ComposerImagePackProvider: ImagePackProviderProtocol {
    enum Failure: Error { case unavailable }
    
    struct Configuration {
        var result: Result<[ImagePack], ImagePackProviderError> = .success([])
    }
    
    var result: Result<[ImagePack], ImagePackProviderError>
    
    init(configuration: Configuration) {
        result = configuration.result
    }
    
    func imagePacks() async -> Result<[ImagePack], ImagePackProviderError> {
        result
    }
    
    func roomImagePacks() async -> Result<[ImagePack], ImagePackProviderError> {
        result
    }
}
