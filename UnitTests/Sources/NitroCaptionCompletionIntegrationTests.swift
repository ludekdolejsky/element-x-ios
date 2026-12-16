// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

@testable import ElementX
import SwiftUI
import Testing

struct NitroCaptionCompletionIntegrationTests {
    @Test("The production caption service publishes Unicode and custom suggestions into the upload screen", arguments: [false, true])
    func captionSuggestions(custom: Bool) async throws {
        let provider = try CaptionEmojiProvider()
        let service = NitroCaptionEmoji.makeCompletionService(roomProxy: JoinedRoomProxyMock(.init()), emojiProvider: provider)
        let mediaProvider = MediaProviderMock(.init())
        let viewModel = MediaUploadPreviewScreenViewModel(mediaURLs: [], caption: nil, title: nil,
                                                          shouldShowCaptionWarning: false, galleryEnabled: false,
                                                          mediaUploadingPreprocessor: MediaUploadingPreprocessor(userSettings: .mock()),
                                                          mediaSenders: [], clientProxy: ClientProxyMock(.init()),
                                                          userIndicatorController: UserIndicatorController(),
                                                          emojiProvider: provider, completionService: service,
                                                          mediaProvider: mediaProvider)
        defer { viewModel.stopProcessing() }
        let context = viewModel.context
        #expect(context.viewState.emojiSuggestions.isEmpty)
        #expect(context.mediaProvider as? MediaProviderMock === mediaProvider)
        let expectedName = custom ? ":wave:" : ":fire:"
        let suggestions = deferFulfillment(context.observe(\.viewState.emojiSuggestions)) { items in
            items.contains { $0.displayName == expectedName }
        }
        let caption = custom ? "Photo :wav" : "Photo :fi"
        context.caption = NSAttributedString(string: caption)
        context.selectedRange = NSRange(location: caption.utf16.count, length: 0)
        context.send(viewAction: .updateEmojiSuggestions)
        let items = try await suggestions.fulfill()
        let selected = try #require(items.first { $0.displayName == expectedName })
        context.send(viewAction: .selectEmoji(selected))
        #expect(context.caption.string == (custom ? "Photo :wave:" : "Photo 🔥"))
        #expect(context.viewState.emojiSuggestions.isEmpty)
        #expect(provider.recordedEmoji == (custom ? "mxc://server/emoji" : "🔥"))
    }
}

private final class CaptionEmojiProvider: EmojiProviderProtocol, NitroComposerEmojiSource {
    let availableCustomEmojis: [CustomEmoji]
    let customEmojiLoadFailed = false
    private(set) var recordedEmoji: String?
    
    init() throws {
        availableCustomEmojis = try [CustomEmoji(shortcode: "wave", body: "Wave", imageURL: #require(URL(string: "mxc://server/emoji")))]
    }
    
    func categories(searchString: String?) async -> [EmojiCategory] {
        [.init(id: "test", emojis: [.init(label: "Fire", unicode: "🔥", keywords: [], shortcodes: ["fire"])])]
    }
    
    func customEmojis() async -> [CustomEmoji] {
        availableCustomEmojis
    }
    
    func frequentlyUsedSystemEmojis() -> [String] {
        []
    }
    
    func markEmojiAsFrequentlyUsed(_ emoji: String) {
        recordedEmoji = emoji
    }
}
