//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

protocol NitroComposerEmojiSource {
    var availableCustomEmojis: [CustomEmoji] { get }
    var customEmojiLoadFailed: Bool { get }
    func customEmojis() async -> [CustomEmoji]
}

/// Supplies composer completions from the same SDK image packs as the native picker.
final class NitroComposerEmojiProvider: EmojiProviderProtocol, NitroComposerEmojiSource {
    private let baseProvider: EmojiProviderProtocol
    private let imagePackProvider: ImagePackProviderProtocol
    private(set) var availableCustomEmojis = [CustomEmoji]()
    private(set) var customEmojiLoadFailed = false
    
    init(baseProvider: EmojiProviderProtocol, imagePackProvider: ImagePackProviderProtocol) {
        self.baseProvider = baseProvider
        self.imagePackProvider = imagePackProvider
    }
    
    func categories(searchString: String?) async -> [EmojiCategory] {
        await baseProvider.categories(searchString: searchString)
    }
    
    func frequentlyUsedSystemEmojis() -> [String] {
        baseProvider.frequentlyUsedSystemEmojis()
    }
    
    func markEmojiAsFrequentlyUsed(_ emoji: String) {
        baseProvider.markEmojiAsFrequentlyUsed(emoji)
    }
    
    func customEmojis() async -> [CustomEmoji] {
        guard case .success(let packs) = await imagePackProvider.imagePacks() else {
            customEmojiLoadFailed = true
            return availableCustomEmojis
        }
        customEmojiLoadFailed = false
        var shortcodes = Set<String>()
        availableCustomEmojis = packs.filter(\.isEmoticonPack).flatMap(\.images).compactMap { image in
            guard image.mediaSource.url.scheme == "mxc", shortcodes.insert(image.shortcode).inserted else { return nil }
            return CustomEmoji(shortcode: image.shortcode, body: image.body, imageURL: image.mediaSource.url)
        }
        return availableCustomEmojis
    }
}

extension EmojiProviderProtocol {
    func customEmojis() async -> [CustomEmoji] {
        guard let source = self as? NitroComposerEmojiSource else { return [] }
        return await source.customEmojis()
    }
    
    func cachedCustomEmojis() -> [CustomEmoji] {
        (self as? NitroComposerEmojiSource)?.availableCustomEmojis ?? []
    }
    
    func shouldRetryLoadingCategories() -> Bool {
        (self as? NitroComposerEmojiSource)?.customEmojiLoadFailed ?? false
    }
}
