//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import MatrixRustSDK
import SwiftUI
import Testing
import UniformTypeIdentifiers
import WysiwygComposer

final class ComposerToolbarViewModelTests {
    private var wysiwygViewModel: WysiwygComposerViewModel!
    private var viewModel: ComposerToolbarViewModel!
    private var completionSuggestionServiceMock: CompletionSuggestionServiceMock!
    private var draftServiceMock: ComposerDraftServiceMock!
    private var appSettings: AppSettings!
    private var cancellables = Set<AnyCancellable>()
    
    init() {
        setupViewModel()
    }
    
    @Test
    func composerFocus() {
        viewModel.process(timelineAction: .setMode(mode: .edit(originalEventOrTransactionID: .eventID("mock"), type: .default)))
        #expect(viewModel.state.bindings.composerFocused)
        viewModel.process(timelineAction: .removeFocus)
        #expect(!viewModel.state.bindings.composerFocused)
    }
    
    @Test
    func composerMode() {
        let mode: ComposerMode = .edit(originalEventOrTransactionID: .eventID("mock"), type: .default)
        viewModel.process(timelineAction: .setMode(mode: mode))
        #expect(viewModel.state.composerMode == mode)
        viewModel.process(timelineAction: .clear)
        #expect(viewModel.state.composerMode == .default)
    }
    
    @Test
    func composerModeIsPublished() async throws {
        let mode: ComposerMode = .edit(originalEventOrTransactionID: .eventID("mock"), type: .default)
        let deferred = deferFulfillment(viewModel.context.$viewState.map(\.composerMode).removeDuplicates().dropFirst()) { $0 == mode }
        viewModel.process(timelineAction: .setMode(mode: mode))
        try await deferred.fulfill()
    }
    
    @Test
    func handleKeyCommand() {
        #expect(viewModel.context.viewState.keyCommands.count == 1)
    }
    
    @Test
    func composerFocusAfterEnablingRTE() {
        viewModel.process(viewAction: .enableTextFormatting)
        #expect(viewModel.state.bindings.composerFocused)
    }
    
    @Test
    func formattingToolbarIsCollapsedByDefault() {
        setupViewModel(formattingEnabled: nil)
        #expect(!viewModel.state.bindings.composerFormattingEnabled)
    }
    
    @Test
    func defaultPlainComposerSendsTypedText() async throws {
        setupViewModel(formattingEnabled: nil)
        viewModel.context.plainComposerText = .init(string: "Hello from the plain composer")
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plain, html, _, _) = action else { return false }
            return plain == "Hello from the plain composer" && html == nil
        }
        
        #expect(viewModel.context.viewState.showSendButton)
        #expect(!viewModel.context.viewState.sendButtonDisabled)
        viewModel.process(viewAction: .sendMessage)
        
        try await deferred.fulfill()
    }
    
    @Test
    func togglingFormattingTransfersComposerContent() async throws {
        setupViewModel(formattingEnabled: false)
        viewModel.context.plainComposerText = .init(string: "Hello **Nitro**")
        let richContentLoaded = deferFulfillment(wysiwygViewModel.$attributedContent) { content in
            content.text.string == "Hello Nitro"
        }
        
        viewModel.context.composerFormattingEnabled = true
        viewModel.process(viewAction: .didToggleFormattingOptions)
        try await richContentLoaded.fulfill()
        #expect(wysiwygViewModel.content.markdown == "Hello __Nitro__")
        
        viewModel.context.composerFormattingEnabled = false
        viewModel.process(viewAction: .didToggleFormattingOptions)
        #expect(viewModel.context.plainComposerText.string == "Hello Nitro")
    }
    
    @Test
    func togglingFormattingPreservesPlainComposerMentions() async throws {
        setupViewModel(formattingEnabled: false)
        viewModel.process(timelineAction: .setText(plainText: "Hello [Alice](https://matrix.to/#/@alice:example.org) and @room",
                                                   htmlText: nil))
        let richContentLoaded = deferFulfillment(wysiwygViewModel.$attributedContent) { content in
            content.text.containsAttribute(.MatrixUserID) { $0 as? String == "@alice:example.org" }
        }
        
        viewModel.context.composerFormattingEnabled = true
        viewModel.process(viewAction: .didToggleFormattingOptions)
        try await richContentLoaded.fulfill()
        
        #expect(wysiwygViewModel.content.html.contains("https://matrix.to/#/@alice:example.org"))
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(_, _, _, intentionalMentions) = action else { return false }
            return intentionalMentions == .init(userIDs: ["@alice:example.org"], atRoom: true)
        }
        viewModel.process(viewAction: .sendMessage)
        try await deferred.fulfill()
    }
    
    @Test
    func togglingFormattingPreservesRichComposerMentions() async throws {
        setupViewModel(formattingEnabled: true)
        wysiwygViewModel.setHtmlContent("""
        Hello <a href="https://matrix.to/#/@alice:example.org">Alice</a>, \
        visit <a href="https://matrix.to/#/%23nitro:example.org">Nitro</a> and notify @room
        """)
        
        viewModel.context.composerFormattingEnabled = false
        viewModel.process(viewAction: .didToggleFormattingOptions)
        
        let attributes = viewModel.context.plainComposerText
        #expect(attributes.containsAttribute(.MatrixUserID) { $0 as? String == "@alice:example.org" })
        #expect(attributes.containsAttribute(.MatrixRoomAlias) { $0 as? String == "#nitro:example.org" })
        #expect(attributes.containsAttribute(.MatrixAllUsersMention) { $0 as? Bool == true })
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(_, _, _, intentionalMentions) = action else { return false }
            return intentionalMentions == .init(userIDs: ["@alice:example.org"], atRoom: true)
        }
        viewModel.process(viewAction: .sendMessage)
        try await deferred.fulfill()
    }
    
    @Test
    func enablingFormattingPreservesComposerAndSelection() {
        viewModel.process(viewAction: .composerAppeared)
        wysiwygViewModel.setMarkdownContent("Keep this text")
        let selection = NSRange(location: 5, length: 4)
        wysiwygViewModel.textView.selectedRange = selection
        
        viewModel.process(viewAction: .enableTextFormatting)
        
        #expect(wysiwygViewModel.content.markdown == "Keep this text")
        #expect(wysiwygViewModel.textView.selectedRange == selection)
    }
    
    @Test
    func rteEnabledAfterSendingMessage() {
        viewModel.process(viewAction: .enableTextFormatting)
        #expect(viewModel.state.bindings.composerFocused)
        viewModel.state.composerEmpty = false
        viewModel.process(viewAction: .sendMessage)
        #expect(viewModel.state.bindings.composerFormattingEnabled)
    }
    
    @Test
    func alertIsShownAfterLinkAction() {
        #expect(viewModel.state.bindings.alertInfo == nil)
        viewModel.process(viewAction: .enableTextFormatting)
        viewModel.process(viewAction: .composerAction(action: .link))
        #expect(viewModel.state.bindings.alertInfo != nil)
    }
    
    @Test
    func suggestions() {
        let suggestions: [SuggestionItem] = [.init(suggestionType: .user(.init(id: "@user_mention_1:matrix.org", displayName: "User 1", avatarURL: nil)), range: .init(), rawSuggestionText: ""),
                                             .init(suggestionType: .user(.init(id: "@user_mention_2:matrix.org", displayName: "User 2", avatarURL: nil)), range: .init(), rawSuggestionText: "")]
        let mockCompletionSuggestionService = CompletionSuggestionServiceMock(configuration: .init(suggestions: suggestions))
        
        let userSettings = UserSettings.mock()
        
        viewModel = ComposerToolbarViewModel(roomProxy: JoinedRoomProxyMock(.init()),
                                             wysiwygViewModel: wysiwygViewModel,
                                             completionSuggestionService: mockCompletionSuggestionService,
                                             mediaProvider: MediaProviderMock(.init()),
                                             mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                             userSettings: userSettings,
                                             analyticsService: AnalyticsServiceMock(.init()),
                                             composerDraftService: draftServiceMock)
        
        #expect(viewModel.state.suggestions == suggestions)
    }
    
    @Test
    func suggestionTrigger() async throws {
        let deferred = deferFulfillment(wysiwygViewModel.$attributedContent) { $0.plainText == "Say :meats" }
        wysiwygViewModel.setMarkdownContent("@user-test")
        wysiwygViewModel.setMarkdownContent("#room-alias-test")
        wysiwygViewModel.setMarkdownContent("Say :meats")
        try await deferred.fulfill()
        
        // The first one is nil because when initialised the view model is empty
        #expect(completionSuggestionServiceMock.setSuggestionTriggerReceivedInvocations == [nil,
                                                                                            .init(type: .user, text: "user-test", range: .init(location: 0, length: 10)),
                                                                                            .init(type: .room, text: "room-alias-test",
                                                                                                  range: .init(location: 0, length: 16)),
                                                                                            .init(type: .emoji, text: "meats", range: .init(location: 4, length: 6))])
    }
    
    @Test
    func selectedUserSuggestion() {
        let suggestion = SuggestionItem(suggestionType: .user(.init(id: "@test:matrix.org", displayName: "Test", avatarURL: nil)), range: .init(), rawSuggestionText: "")
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        // The display name can be used for HTML injection in the rich text editor and it's useless anyway as the clients don't use it when resolving display names
        #expect(wysiwygViewModel.content.html == "<a href=\"https://matrix.to/#/@test:matrix.org\">@test:matrix.org</a> ")
    }
    
    @Test
    func selectedRoomSuggestion() {
        let suggestion = SuggestionItem(suggestionType: .room(.init(id: "!room:matrix.org",
                                                                    canonicalAlias: "#room-alias:matrix.org",
                                                                    name: "Room",
                                                                    avatar: .room(id: "!room:matrix.org",
                                                                                  name: "Room",
                                                                                  avatarURL: nil))),
                                        range: .init(), rawSuggestionText: "")
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        // The display name can be used for HTML injection in the rich text editor and it's useless anyway as the clients don't use it when resolving display names
        
        #expect(wysiwygViewModel.content.html == "<a href=\"https://matrix.to/#/%23room-alias:matrix.org\">#room-alias:matrix.org</a> ")
    }
    
    @Test("A selected user suggestion is mentioned with a Matrix URI when configured, and the editor still treats it as a mention")
    func selectedUserSuggestionAsURI() {
        setUpViewModel(permalinkType: .uri)
        let suggestion = SuggestionItem(suggestionType: .user(.init(id: "@test:matrix.org", displayName: "Test", avatarURL: nil)), range: .init(), rawSuggestionText: "")
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        #expect(wysiwygViewModel.content.html == "<a href=\"matrix:u/test:matrix.org\">@test:matrix.org</a>\u{00A0}")
        #expect(wysiwygViewModel.getMentionsState().userIds == ["@test:matrix.org"])
    }
    
    @Test("A selected room suggestion is mentioned with a Matrix URI when configured, and the editor still treats it as a mention")
    func selectedRoomSuggestionAsURI() {
        setUpViewModel(permalinkType: .uri)
        let suggestion = SuggestionItem(suggestionType: .room(.init(id: "!room:matrix.org",
                                                                    canonicalAlias: "#room-alias:matrix.org",
                                                                    name: "Room",
                                                                    avatar: .room(id: "!room:matrix.org",
                                                                                  name: "Room",
                                                                                  avatarURL: nil))),
                                        range: .init(), rawSuggestionText: "")
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        #expect(wysiwygViewModel.content.html == "<a href=\"matrix:r/room-alias:matrix.org\">#room-alias:matrix.org</a>\u{00A0}")
        #expect(wysiwygViewModel.getMentionsState().roomAliases == ["#room-alias:matrix.org"])
    }
    
    @Test
    func allUsersSuggestion() throws {
        let suggestion = SuggestionItem(suggestionType: .allUsers(.room(id: "", name: nil, avatarURL: nil)), range: .init(), rawSuggestionText: "")
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        var string = "@room"
        try string.unicodeScalars.append(#require(UnicodeScalar(String.nbsp)))
        #expect(wysiwygViewModel.content.html == string)
    }
    
    @Test("User mentions become editor attachments after the composer appears")
    func userMentionInRichComposer() {
        viewModel.context.send(viewAction: .composerAppeared)
        let userID = "@test:matrix.org"
        let suggestion = SuggestionItem(suggestionType: .user(.init(id: userID, displayName: "Test", avatarURL: nil)), range: .init(), rawSuggestionText: "")
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        let attachment = wysiwygViewModel.textView.attributedText.attribute(.attachment, at: 0, effectiveRange: nil) as? PillTextAttachment
        #expect(attachment?.pillData?.type == .user(userID: userID))
    }
    
    @Test("Room mentions become editor attachments after the composer appears")
    func roomMentionInRichComposer() {
        viewModel.context.send(viewAction: .composerAppeared)
        let roomAlias = "#test:matrix.org"
        let suggestion = SuggestionItem(suggestionType: .room(.init(id: "room-id", canonicalAlias: roomAlias, name: "Room", avatar: .room(id: "room-id", name: "Room", avatarURL: nil))), range: .init(), rawSuggestionText: "")
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        let attachment = wysiwygViewModel.textView.attributedText.attribute(.attachment, at: 0, effectiveRange: nil) as? PillTextAttachment
        #expect(attachment?.pillData?.type == .roomAlias(roomAlias))
    }
    
    @Test("Room-wide mentions become editor attachments after the composer appears")
    func roomWideMentionInRichComposer() {
        viewModel.context.send(viewAction: .composerAppeared)
        let suggestion = SuggestionItem(suggestionType: .allUsers(.room(id: "", name: nil, avatarURL: nil)), range: .init(), rawSuggestionText: "")
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        let attachment = wysiwygViewModel.textView.attributedText.attribute(.attachment, at: 0, effectiveRange: nil) as? PillTextAttachment
        #expect(attachment?.pillData?.type == .allUsers)
    }
    
    @Test
    func intentionalMentions() async throws {
        wysiwygViewModel.setHtmlContent("""
        <p>Hello @room \
        and especially hello to <a href=\"https://matrix.to/#/@test:matrix.org\">Test</a></p>
        """)
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            switch action {
            case let .sendMessage(_, _, _, intentionalMentions):
                return intentionalMentions == IntentionalMentions(userIDs: ["@test:matrix.org"], atRoom: true)
            default:
                return false
            }
        }
        viewModel.context.send(viewAction: .sendMessage)
        
        try await deferred.fulfill()
    }
    
    @Test("A custom emoji from the picker retains escaped Matrix HTML without recording usage twice")
    func customEmojiFromPicker() async throws {
        let customEmoji = try CustomEmoji(shortcode: "party\"",
                                          body: "A&B \"<>\"",
                                          imageURL: #require(URL(string: "mxc://example.org/party")))
        let emoji = try ExpressionPickerItem.customImage(.init(shortcode: customEmoji.shortcode,
                                                               body: customEmoji.body,
                                                               mediaSource: MediaSourceProxy(url: customEmoji.imageURL, mimeType: nil)))
        let emojiProvider = ComposerTestEmojiProvider(categories: [])
        setupViewModel(emojiProvider: emojiProvider)
        let expectedHTML = #"<img data-mx-emoticon src="mxc://example.org/party" alt="A&amp;B &quot;&lt;&gt;&quot;" title="party&quot;" height="32" />"#
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plain, html, mode, intentionalMentions) = action else {
                return false
            }
            return plain == ":party\":" &&
                html == expectedHTML &&
                mode == .default &&
                intentionalMentions == .empty
        }
        
        viewModel.sendEmoji(emoji)
        
        try await deferred.fulfill()
        #expect(emojiProvider.recordedUsages.isEmpty)
    }
    
    @Test
    func selectedCustomEmojiSuggestionUsesShortcodeWithCollapsedToolbar() throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let emojiItem = NitroComposerEmoji(label: "Meatspin",
                                           unicode: ":meatspin:",
                                           keywords: [],
                                           shortcodes: ["meatspin"],
                                           customEmoji: customEmoji)
        let suggestion = SuggestionItem(suggestionType: .emoji(emojiItem),
                                        range: .init(location: 0, length: 6),
                                        rawSuggestionText: "meats")
        setupViewModel(formattingEnabled: false)
        viewModel.context.plainComposerText = .init(string: ":meats")
        viewModel.context.selectedRange = .init(location: 6, length: 0)
        
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        #expect(viewModel.context.plainComposerText.string == ":meatspin:")
        #expect(viewModel.context.selectedRange == .init(location: 10, length: 0))
    }
    
    @Test
    func selectedCustomEmojiSuggestionUsesShortcodeInRichComposer() throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let emojiItem = NitroComposerEmoji(label: "Meatspin",
                                           unicode: ":meatspin:",
                                           keywords: [],
                                           shortcodes: ["meatspin"],
                                           customEmoji: customEmoji)
        let suggestion = SuggestionItem(suggestionType: .emoji(emojiItem),
                                        range: .init(location: 4, length: 4),
                                        rawSuggestionText: "mea")
        wysiwygViewModel.setMarkdownContent("Say :mea")
        wysiwygViewModel.setMarkdownContent("Say :meats")
        
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        #expect(wysiwygViewModel.content.markdown == "Say :meatspin:")
        #expect(wysiwygViewModel.textView.selectedRange == .init(location: 14, length: 0))
    }
    
    @Test
    func selectedSystemEmojiSuggestionUsesUnicodeWithCollapsedToolbar() {
        let emojiItem = NitroComposerEmoji(label: "Grinning face",
                                           unicode: "😀",
                                           keywords: ["smile"],
                                           shortcodes: ["grinning"])
        let suggestion = SuggestionItem(suggestionType: .emoji(emojiItem),
                                        range: .init(location: 4, length: 4),
                                        rawSuggestionText: "gri")
        setupViewModel(formattingEnabled: false)
        viewModel.context.plainComposerText = .init(string: "Say :gri now")
        viewModel.context.selectedRange = .init(location: 8, length: 0)
        
        viewModel.context.send(viewAction: .selectedSuggestion(suggestion))
        
        #expect(viewModel.context.plainComposerText.string == "Say 😀 now")
        #expect(viewModel.context.selectedRange == .init(location: 6, length: 0))
    }
    
    @Test
    func customEmojiFormatterOnlyTransformsEligibleTextNodes() throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let source = #"<p>:meatspin: <code>:meatspin:</code> <a href=":meatspin:">:meatspin:</a> :unknown:</p>"#
        let image = #"<img data-mx-emoticon src="mxc://example.org/meatspin" alt="Meatspin" title="meatspin" height="32" />"#
        
        let result = CustomEmojiMessageContent.renderingCustomEmojis(in: source, customEmojis: [customEmoji])
        
        #expect(result == "<p>\(image) <code>:meatspin:</code> <a href=\":meatspin:\">:meatspin:</a> :unknown:</p>")
    }
    
    @Test
    func customEmojiFormatterUsesFirstDuplicateShortcode() throws {
        let currentEmoji = try CustomEmoji(shortcode: "shared",
                                           body: "Current",
                                           imageURL: #require(URL(string: "mxc://example.org/current")))
        let globalEmoji = try CustomEmoji(shortcode: "shared",
                                          body: "Global",
                                          imageURL: #require(URL(string: "mxc://example.org/global")))
        
        let result = CustomEmojiMessageContent.renderingCustomEmojis(in: ":shared:",
                                                                     customEmojis: [currentEmoji, globalEmoji])
        
        #expect(result?.contains(#"src="mxc://example.org/current""#) == true)
        #expect(result?.contains("mxc://example.org/global") == false)
    }
    
    @Test
    func customEmojiFormatterRestoresShortcodeForEditing() {
        let source = #"<strong>Hello</strong> <img data-mx-emoticon src="mxc://example.org/meatspin" alt="Meatspin" title="meatspin" height="32" />"#
        
        #expect(CustomEmojiMessageContent.restoringShortcodes(in: source) == "<strong>Hello</strong> :meatspin:")
    }
    
    @Test
    func customEmojiFormatterRestoresExactMetadataForRoundTrip() throws {
        let source = #"<img data-mx-emoticon src="mxc://original.example/asset" alt="Original body" title="shared" height="32" />"#
        
        let restoration = CustomEmojiMessageContent.restoringCustomEmojis(in: source)
        let emoji = try #require(restoration.customEmojis.first)
        
        #expect(restoration.html == ":shared:")
        #expect(emoji.shortcode == "shared")
        #expect(emoji.body == "Original body")
        #expect(emoji.imageURL.absoluteString == "mxc://original.example/asset")
    }
    
    @Test
    func customEmojiFormatterRestoresSanitizedEmojiUsingPlainFallback() throws {
        let source = #"Look <img src="mxc://original.example/asset" alt="Original body" title="shared" height="32" /> now"#
        
        let restoration = CustomEmojiMessageContent.restoringCustomEmojis(in: source, fallbackBody: "Look :shared: now")
        let emoji = try #require(restoration.customEmojis.first)
        
        #expect(restoration.html == "Look :shared: now")
        #expect(emoji.shortcode == "shared")
        #expect(emoji.body == "Original body")
        #expect(emoji.imageURL.absoluteString == "mxc://original.example/asset")
    }
    
    @Test
    func customEmojiFormatterRequiresExactEmoticonAttribute() {
        let source = #"<img src="mxc://example.org/plain" alt="contains data-mx-emoticon text" title="plain" />"#
        
        #expect(CustomEmojiMessageContent.restoringShortcodes(in: source) == source)
    }
    
    @Test
    func sendCustomEmojiShortcodePreservesPlainFallback() async throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let emojiItem = NitroComposerEmoji(label: "Meatspin",
                                           unicode: ":meatspin:",
                                           keywords: [],
                                           shortcodes: ["meatspin"],
                                           customEmoji: customEmoji)
        setupViewModel(emojiProvider: ComposerTestEmojiProvider(categories: [.init(id: "custom", emojis: [emojiItem])]))
        wysiwygViewModel.setMarkdownContent("Hello :meatspin:")
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plain, html, _, _) = action else { return false }
            return plain == "Hello :meatspin:"
                && html?.contains("data-mx-emoticon") == true
                && html?.contains("title=\"meatspin\"") == true
        }
        
        viewModel.context.send(viewAction: .sendMessage)
        
        try await deferred.fulfill()
    }
    
    @Test
    func sendCustomEmojiWithCollapsedToolbarPreservesLiteralText() async throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let emojiItem = NitroComposerEmoji(label: "Meatspin",
                                           unicode: ":meatspin:",
                                           keywords: [],
                                           shortcodes: ["meatspin"],
                                           customEmoji: customEmoji)
        setupViewModel(emojiProvider: ComposerTestEmojiProvider(categories: [.init(id: "custom", emojis: [emojiItem])]),
                       formattingEnabled: false)
        let source = "**literal** <tag> :meatspin:\n_next_"
        viewModel.context.plainComposerText = .init(string: source)
        let image = #"<img data-mx-emoticon src="mxc://example.org/meatspin" alt="Meatspin" title="meatspin" height="32" />"#
        let expectedHTML = "**literal** &lt;tag&gt; \(image)<br />_next_"
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plain, html, _, _) = action else { return false }
            return plain == source && html == expectedHTML
        }
        
        viewModel.context.send(viewAction: .sendMessage)
        
        try await deferred.fulfill()
    }
    
    @Test
    func sendCustomEmojiShortcodeFromRichComposerPreservesFallbackAndFormatting() async throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let emojiItem = NitroComposerEmoji(label: "Meatspin",
                                           unicode: ":meatspin:",
                                           keywords: [],
                                           shortcodes: ["meatspin"],
                                           customEmoji: customEmoji)
        setupViewModel(emojiProvider: ComposerTestEmojiProvider(categories: [.init(id: "custom", emojis: [emojiItem])]))
        wysiwygViewModel.setMarkdownContent("**Hello** :meatspin:")
        let expectedPlain = wysiwygViewModel.content.markdown
        #expect(expectedPlain.contains(":meatspin:"))
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plain, html, _, _) = action else { return false }
            return plain == expectedPlain
                && html?.contains("<strong>Hello</strong>") == true
                && html?.contains("data-mx-emoticon") == true
                && html?.contains("title=\"meatspin\"") == true
        }
        
        viewModel.context.send(viewAction: .sendMessage)
        
        try await deferred.fulfill()
    }
    
    @Test
    func loadsEmojiProviderBeforeSendingShortcodeWithColdCache() async throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let emojiItem = NitroComposerEmoji(label: "Meatspin",
                                           unicode: ":meatspin:",
                                           keywords: [],
                                           shortcodes: ["meatspin"],
                                           customEmoji: customEmoji)
        let emojiProvider = ComposerTestEmojiProvider(categories: [.init(id: "custom", emojis: [emojiItem])],
                                                      cacheLoaded: false)
        setupViewModel(emojiProvider: emojiProvider)
        wysiwygViewModel.setMarkdownContent("Hello :meatspin:")
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plain, html, _, _) = action else { return false }
            return plain == "Hello :meatspin:"
                && html?.contains("data-mx-emoticon") == true
                && html?.contains("title=\"meatspin\"") == true
        }
        
        viewModel.context.send(viewAction: .sendMessage)
        
        try await deferred.fulfill()
        #expect(emojiProvider.categoryRequests == 1)
    }
    
    @Test(arguments: [true, false])
    func editingCustomEmojiPreservesOriginalMXCOverProviderDuplicate(formattingEnabled: Bool) async throws {
        let providerEmoji = try CustomEmoji(shortcode: "shared",
                                            body: "Provider",
                                            imageURL: #require(URL(string: "mxc://provider.example/asset")))
        let providerItem = NitroComposerEmoji(label: "Provider",
                                              unicode: ":shared:",
                                              keywords: [],
                                              shortcodes: ["shared"],
                                              customEmoji: providerEmoji)
        setupViewModel(emojiProvider: ComposerTestEmojiProvider(categories: [.init(id: "custom", emojis: [providerItem])]))
        viewModel.context.composerFormattingEnabled = formattingEnabled
        let sourceHTML = #"Hello <img data-mx-emoticon src="mxc://original.example/asset" alt="Original" title="shared" height="32" />"#
        viewModel.process(timelineAction: .setText(plainText: "Hello :shared:", htmlText: sourceHTML))
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(_, html, _, _) = action else { return false }
            return html?.contains("mxc://original.example/asset") == true
                && html?.contains("mxc://provider.example/asset") == false
        }
        
        viewModel.process(viewAction: .sendMessage)
        
        try await deferred.fulfill()
    }
    
    @Test
    func editingSanitizedCustomEmojiRestoresTextAndPreservesOriginalMXC() async throws {
        let sourceHTML = #"Hello <img src="mxc://original.example/asset" alt="Original" title="shared" height="32" />"#
        viewModel.process(timelineAction: .setText(plainText: "Hello :shared:", htmlText: sourceHTML))
        
        #expect(wysiwygViewModel.content.markdown == "Hello :shared:")
        #expect(!wysiwygViewModel.isContentEmpty)
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plain, html, _, _) = action else { return false }
            return plain == "Hello :shared:"
                && html?.contains("mxc://original.example/asset") == true
                && html?.contains("data-mx-emoticon") == true
        }
        viewModel.process(viewAction: .sendMessage)
        try await deferred.fulfill()
    }
    
    @Test
    func customEmojiDraftPreservesOriginalMXCAndCollapsedToolbar() async throws {
        let sourceHTML = #"Hello <img data-mx-emoticon src="mxc://original.example/asset" alt="Original" title="shared" height="32" />"#
        viewModel.context.composerFormattingEnabled = false
        viewModel.process(timelineAction: .setText(plainText: "Hello :shared:", htmlText: sourceHTML))
        
        var capturedDraft: ComposerDraftProxy?
        await waitForConfirmation("Save custom emoji draft") { confirmation in
            draftServiceMock.saveDraftClosure = { draft in
                capturedDraft = draft
                confirmation()
                return .success(())
            }
            viewModel.saveDraft()
        }
        let draft = try #require(capturedDraft)
        let draftHTML = try #require(draft.htmlText)
        #expect(draftHTML.contains("mxc://original.example/asset"))
        
        setupViewModel { .success(draft) }
        await viewModel.loadDraft()
        #expect(!viewModel.context.composerFormattingEnabled)
        #expect(viewModel.context.plainComposerText.string == "Hello :shared:")
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(_, html, _, _) = action else { return false }
            return html?.contains("mxc://original.example/asset") == true
        }
        viewModel.process(viewAction: .sendMessage)
        try await deferred.fulfill()
    }
    
    @Test
    func encryptedRoomRequiresCustomEmojiMediaAcknowledgement() async throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let emojiItem = NitroComposerEmoji(label: "Meatspin",
                                           unicode: ":meatspin:",
                                           keywords: [],
                                           shortcodes: ["meatspin"],
                                           customEmoji: customEmoji)
        setupViewModel(emojiProvider: ComposerTestEmojiProvider(categories: [.init(id: "custom", emojis: [emojiItem])]),
                       isEncrypted: true,
                       formattingEnabled: false)
        viewModel.context.plainComposerText = .init(string: ":meatspin:")
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case .sendMessage = action else { return false }
            return true
        }
        let alertDeferred = deferFulfillment(viewModel.context.$viewState) { $0.bindings.alertInfo != nil }
        
        viewModel.process(viewAction: .sendMessage)
        try await alertDeferred.fulfill()
        #expect(viewModel.context.alertInfo != nil)
        #expect(!appSettings.hasAcknowledgedCustomEmojiMediaWarning)
        viewModel.context.alertInfo?.secondaryButton?.action?()
        
        try await deferred.fulfill()
        #expect(appSettings.hasAcknowledgedCustomEmojiMediaWarning)
        #expect(viewModel.context.alertInfo == nil)
    }
    
    // MARK: - Draft
    
    @Test
    func saveDraftPlainText() async throws {
        wysiwygViewModel.setMarkdownContent("Hello world!")
        
        var capturedDraft: ComposerDraftProxy?
        await waitForConfirmation("Save draft") { confirmation in
            draftServiceMock.saveDraftClosure = { draft in
                capturedDraft = draft
                confirmation()
                return .success(())
            }
            viewModel.saveDraft()
        }
        
        let draft = try #require(capturedDraft)
        #expect(draft.plainText == "Hello world!")
        #expect(draft.htmlText == "Hello world!")
        #expect(draft.draftType == .newMessage)
        #expect(draftServiceMock.saveDraftCallsCount == 1)
        #expect(!draftServiceMock.clearDraftCalled)
        #expect(!draftServiceMock.loadDraftCalled)
    }
    
    @Test
    func saveDraftFormattedText() async throws {
        viewModel.context.composerFormattingEnabled = true
        wysiwygViewModel.setHtmlContent("<strong>Hello</strong> world!")
        
        var capturedDraft: ComposerDraftProxy?
        await waitForConfirmation("Save draft") { confirmation in
            draftServiceMock.saveDraftClosure = { draft in
                capturedDraft = draft
                confirmation()
                return .success(())
            }
            viewModel.saveDraft()
        }
        
        let draft = try #require(capturedDraft)
        #expect(draft.plainText == "__Hello__ world!")
        #expect(draft.htmlText == "<strong>Hello</strong> world!")
        #expect(draft.draftType == .newMessage)
        #expect(draftServiceMock.saveDraftCallsCount == 1)
        #expect(!draftServiceMock.clearDraftCalled)
        #expect(!draftServiceMock.loadDraftCalled)
    }
    
    @Test
    func saveDraftEdit() async throws {
        viewModel.process(timelineAction: .setMode(mode: .edit(originalEventOrTransactionID: .eventID("testID"), type: .default)))
        wysiwygViewModel.setMarkdownContent("Hello world!")
        
        var capturedDraft: ComposerDraftProxy?
        await waitForConfirmation("Save draft") { confirmation in
            draftServiceMock.saveDraftClosure = { draft in
                capturedDraft = draft
                confirmation()
                return .success(())
            }
            viewModel.saveDraft()
        }
        
        let draft = try #require(capturedDraft)
        #expect(draft.plainText == "Hello world!")
        #expect(draft.htmlText == "Hello world!")
        #expect(draft.draftType == .edit(eventID: "testID"))
        #expect(draftServiceMock.saveDraftCallsCount == 1)
        #expect(!draftServiceMock.clearDraftCalled)
        #expect(!draftServiceMock.loadDraftCalled)
    }
    
    @Test
    func saveDraftReply() async throws {
        viewModel.process(timelineAction: .setMode(mode: .reply(eventID: "testID",
                                                                replyDetails: .loaded(sender: .init(id: ""),
                                                                                      eventID: "testID",
                                                                                      eventContent: .message(.text(.init(body: "reply text")))),
                                                                isThread: false)))
        wysiwygViewModel.setMarkdownContent("Hello world!")
        
        var capturedDraft: ComposerDraftProxy?
        await waitForConfirmation("Save draft") { confirmation in
            draftServiceMock.saveDraftClosure = { draft in
                capturedDraft = draft
                confirmation()
                return .success(())
            }
            viewModel.saveDraft()
        }
        
        let draft = try #require(capturedDraft)
        #expect(draft.plainText == "Hello world!")
        #expect(draft.htmlText == "Hello world!")
        #expect(draft.draftType == .reply(eventID: "testID"))
        #expect(draftServiceMock.saveDraftCallsCount == 1)
        #expect(!draftServiceMock.clearDraftCalled)
        #expect(!draftServiceMock.loadDraftCalled)
    }
    
    @Test
    func saveDraftWhenEmptyReply() async throws {
        viewModel.context.composerFormattingEnabled = false
        viewModel.process(timelineAction: .setMode(mode: .reply(eventID: "testID",
                                                                replyDetails: .loaded(sender: .init(id: ""),
                                                                                      eventID: "testID",
                                                                                      eventContent: .message(.text(.init(body: "reply text")))),
                                                                isThread: false)))
        
        var capturedDraft: ComposerDraftProxy?
        await waitForConfirmation("Save draft") { confirmation in
            draftServiceMock.saveDraftClosure = { draft in
                capturedDraft = draft
                confirmation()
                return .success(())
            }
            viewModel.saveDraft()
        }
        
        let draft = try #require(capturedDraft)
        #expect(draft.plainText == "")
        #expect(draft.htmlText == nil)
        #expect(draft.draftType == .reply(eventID: "testID"))
        #expect(draftServiceMock.saveDraftCallsCount == 1)
        #expect(!draftServiceMock.clearDraftCalled)
        #expect(!draftServiceMock.loadDraftCalled)
    }
    
    @Test
    func clearDraftWhenEmptyNormalMessage() async {
        viewModel.context.composerFormattingEnabled = false
        
        await waitForConfirmation("Clear draft") { confirmation in
            draftServiceMock.clearDraftClosure = {
                confirmation()
                return .success(())
            }
            viewModel.saveDraft()
        }
        
        #expect(!draftServiceMock.saveDraftCalled)
        #expect(draftServiceMock.clearDraftCallsCount == 1)
        #expect(!draftServiceMock.loadDraftCalled)
    }
    
    @Test
    func clearDraftForNonTextMode() async {
        let waveformData: [Float] = Array(repeating: 1.0, count: 1000)
        wysiwygViewModel.setMarkdownContent("Hello world!")
        viewModel.process(timelineAction: .setMode(mode: .previewVoiceMessage(state: AudioPlayerState(id: .recorderPreview, title: "", duration: 10.0),
                                                                              waveform: .data(waveformData),
                                                                              isUploading: false)))
        
        await waitForConfirmation("Clear draft") { confirmation in
            draftServiceMock.clearDraftClosure = {
                confirmation()
                return .success(())
            }
            viewModel.saveDraft()
        }
        
        #expect(!draftServiceMock.saveDraftCalled)
        #expect(draftServiceMock.clearDraftCallsCount == 1)
        #expect(!draftServiceMock.loadDraftCalled)
    }
    
    @Test
    func nothingToRestore() async {
        viewModel.context.composerFormattingEnabled = false
        draftServiceMock.loadDraftClosure = {
            .success(nil)
        }
        
        await viewModel.loadDraft()
        #expect(!viewModel.context.composerFormattingEnabled)
        #expect(viewModel.state.composerEmpty)
        #expect(viewModel.state.composerMode == .default)
    }
    
    @Test
    func restoreNormalPlainTextMessage() async {
        viewModel.context.composerFormattingEnabled = false
        draftServiceMock.loadDraftClosure = {
            .success(.init(plainText: "Hello world!",
                           htmlText: nil,
                           draftType: .newMessage))
        }
        await viewModel.loadDraft()
        
        #expect(!viewModel.context.composerFormattingEnabled)
        #expect(viewModel.state.composerMode == .default)
        #expect(viewModel.context.plainComposerText == NSAttributedString(string: "Hello world!"))
    }
    
    @Test
    func restoreNormalFormattedTextMessage() async throws {
        viewModel.context.composerFormattingEnabled = false
        
        try await confirmation { confirmation in
            draftServiceMock.loadDraftClosure = {
                defer { confirmation() }
                return .success(.init(plainText: "__Hello__ world!",
                                      htmlText: "<strong>Hello</strong> world!",
                                      draftType: .newMessage))
            }
            
            let deferred = deferFulfillment(wysiwygViewModel.$isContentEmpty) { !$0 }
            await viewModel.loadDraft()
            try await deferred.fulfill()
        }
        
        #expect(viewModel.context.composerFormattingEnabled)
        #expect(viewModel.state.composerMode == .default)
        #expect(wysiwygViewModel.content.html == "<strong>Hello</strong> world!")
        #expect(wysiwygViewModel.content.markdown == "__Hello__ world!")
    }
    
    @Test
    func restoreEdit() async {
        viewModel.context.composerFormattingEnabled = false
        draftServiceMock.loadDraftClosure = {
            .success(.init(plainText: "Hello world!",
                           htmlText: nil,
                           draftType: .edit(eventID: "testID")))
        }
        await viewModel.loadDraft()
        
        #expect(!viewModel.context.composerFormattingEnabled)
        #expect(viewModel.state.composerMode == .edit(originalEventOrTransactionID: .eventID("testID"), type: .default))
        #expect(viewModel.context.plainComposerText == NSAttributedString(string: "Hello world!"))
    }
    
    @Test("A saved reply loads its details after first presenting its loading state")
    func restoreReply() async throws {
        let testEventID = "testID"
        let text = "Hello world!"
        let loadedReply = TimelineItemReplyDetails.loaded(sender: .init(id: "userID",
                                                                        displayName: "Username"),
                                                          eventID: testEventID,
                                                          eventContent: .message(.text(.init(body: "Reply text"))))
        
        viewModel.context.composerFormattingEnabled = false
        draftServiceMock.loadDraftClosure = {
            .success(.init(plainText: text,
                           htmlText: nil,
                           draftType: .reply(eventID: testEventID)))
        }
        
        let deferredReplyLoaded = deferFulfillment(viewModel.context.$viewState) {
            $0.composerMode == .reply(eventID: testEventID, replyDetails: loadedReply, isThread: true)
        }
        let (replyRelease, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let released = deferFulfillment(replyRelease, timeout: .seconds(5)) { true }
        draftServiceMock.getReplyEventIDClosure = { eventID in
            #expect(eventID == testEventID)
            _ = try? await released.fulfill()
            return .success(.init(details: loadedReply,
                                  isThreaded: true))
        }
        await viewModel.loadDraft()
        
        #expect(!viewModel.context.composerFormattingEnabled)
        // Testing the loading state first
        #expect(viewModel.state.composerMode == .reply(eventID: testEventID,
                                                       replyDetails: .loading(eventID: testEventID),
                                                       isThread: false))
        #expect(viewModel.context.plainComposerText == NSAttributedString(string: text))
        
        continuation.yield()
        try await deferredReplyLoaded.fulfill()
        #expect(viewModel.state.composerMode == .reply(eventID: testEventID,
                                                       replyDetails: loadedReply,
                                                       isThread: true))
    }
    
    @Test("Cancelling a restored reply ignores its late details")
    func cancelRestoredReply() async throws {
        let testEventID = "testID"
        let text = "Hello world!"
        let loadedReply = TimelineItemReplyDetails.loaded(sender: .init(id: "userID", displayName: "Username"),
                                                          eventID: testEventID,
                                                          eventContent: .message(.text(.init(body: "Reply text"))))
        
        viewModel.context.composerFormattingEnabled = false
        draftServiceMock.loadDraftClosure = {
            .success(.init(plainText: text,
                           htmlText: nil,
                           draftType: .reply(eventID: testEventID)))
        }
        
        let replyLoadedSubject = PassthroughSubject<Void, Never>()
        let deferredReplyLoaded = deferFulfillment(replyLoadedSubject) { _ in true }
        let (replyRelease, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let released = deferFulfillment(replyRelease, timeout: .seconds(5)) { true }
        draftServiceMock.getReplyEventIDClosure = { eventID in
            defer { replyLoadedSubject.send(()) }
            #expect(eventID == testEventID)
            _ = try? await released.fulfill()
            return .success(.init(details: loadedReply,
                                  isThreaded: true))
        }
        await viewModel.loadDraft()
        
        #expect(!viewModel.context.composerFormattingEnabled)
        // Testing the loading state first
        #expect(viewModel.state.composerMode == .reply(eventID: testEventID,
                                                       replyDetails: .loading(eventID: testEventID),
                                                       isThread: false))
        #expect(viewModel.context.plainComposerText == NSAttributedString(string: text))
        
        // Now we change the state to cancel the reply mode update
        viewModel.process(viewAction: .cancelReply)
        continuation.yield()
        try await deferredReplyLoaded.fulfill()
        #expect(viewModel.state.composerMode == .default)
    }
    
    @Test
    func saveVolatileDraftWhenEditing() {
        wysiwygViewModel.setMarkdownContent("Hello world!")
        viewModel.process(timelineAction: .setMode(mode: .edit(originalEventOrTransactionID: .eventID(UUID().uuidString), type: .default)))
        
        let draft = draftServiceMock.saveVolatileDraftReceivedDraft
        #expect(draft != nil)
        #expect(draft?.plainText == "Hello world!")
        #expect(draft?.htmlText == "Hello world!")
        #expect(draft?.draftType == .newMessage)
    }
    
    @Test
    func restoreVolatileDraftWhenCancellingEdit() async {
        await waitForConfirmation("Volatile draft loaded") { confirmation in
            draftServiceMock.loadVolatileDraftClosure = {
                defer { confirmation() }
                return .init(plainText: "Hello world",
                             htmlText: nil,
                             draftType: .newMessage)
            }
            DispatchQueue.main.async {
                self.viewModel.process(viewAction: .cancelEdit)
            }
        }
        #expect(viewModel.context.plainComposerText == NSAttributedString(string: "Hello world"))
    }
}

extension ComposerToolbarViewModelTests {
    @Test
    func sendingUnchangedPlainTextEditCancelsTheEdit() {
        viewModel.context.composerFormattingEnabled = false
        let mode: ComposerMode = .edit(originalEventOrTransactionID: .eventID("mock"), type: .default)
        viewModel.process(timelineAction: .setMode(mode: mode))
        viewModel.process(timelineAction: .setText(plainText: "Hello world!", htmlText: nil))
        
        let sentMessages = collectSentMessages()
        viewModel.process(viewAction: .sendMessage)
        
        #expect(sentMessages.value.isEmpty)
        #expect(viewModel.state.composerMode == .default)
        #expect(viewModel.context.plainComposerText.string.isEmpty)
    }
    
    @Test
    func sendingUnchangedRichTextEditCancelsTheEdit() {
        viewModel.context.composerFormattingEnabled = true
        let mode: ComposerMode = .edit(originalEventOrTransactionID: .eventID("mock"), type: .default)
        viewModel.process(timelineAction: .setMode(mode: mode))
        viewModel.process(timelineAction: .setText(plainText: "Hello **world**!", htmlText: "Hello <strong>world</strong>!"))
        viewModel.state.composerEmpty = false
        
        let sentMessages = collectSentMessages()
        viewModel.process(viewAction: .sendMessage)
        
        #expect(sentMessages.value.isEmpty)
        #expect(viewModel.state.composerMode == .default)
        #expect(wysiwygViewModel.content.markdown.isEmpty)
    }
    
    @Test
    func sendingUnchangedEditRestoresTheVolatileDraft() {
        viewModel.context.composerFormattingEnabled = false
        viewModel.context.plainComposerText = .init(string: "Work in progress")
        let mode: ComposerMode = .edit(originalEventOrTransactionID: .eventID("mock"), type: .default)
        viewModel.process(timelineAction: .setMode(mode: mode))
        viewModel.process(timelineAction: .setText(plainText: "Hello world!", htmlText: nil))
        draftServiceMock.loadVolatileDraftReturnValue = .init(plainText: "Work in progress", htmlText: nil, draftType: .newMessage)
        
        let sentMessages = collectSentMessages()
        viewModel.process(viewAction: .sendMessage)
        
        #expect(sentMessages.value.isEmpty)
        #expect(viewModel.state.composerMode == .default)
        #expect(viewModel.context.plainComposerText.string == "Work in progress")
        #expect(draftServiceMock.clearVolatileDraftCallsCount == 1)
    }
    
    @Test
    func sendingUnchangedCaptionEditCancelsTheEdit() {
        viewModel.context.composerFormattingEnabled = false
        let mode: ComposerMode = .edit(originalEventOrTransactionID: .eventID("mock"), type: .editCaption)
        viewModel.process(timelineAction: .setMode(mode: mode))
        viewModel.process(timelineAction: .setText(plainText: "A caption", htmlText: nil))
        
        let sentMessages = collectSentMessages()
        viewModel.process(viewAction: .sendMessage)
        
        #expect(sentMessages.value.isEmpty)
        #expect(viewModel.state.composerMode == .default)
    }
    
    @Test
    func sendingChangedEditSendsTheEdit() async throws {
        viewModel.context.composerFormattingEnabled = false
        let mode: ComposerMode = .edit(originalEventOrTransactionID: .eventID("mock"), type: .default)
        viewModel.process(timelineAction: .setMode(mode: mode))
        viewModel.process(timelineAction: .setText(plainText: "Hello world!", htmlText: nil))
        viewModel.context.plainComposerText = .init(string: "Hello world, edited!")
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plainText, _, sentMode, _) = action else { return false }
            return plainText == "Hello world, edited!" && sentMode == mode
        }
        viewModel.process(viewAction: .sendMessage)
        try await deferred.fulfill()
    }
    
    @Test
    func sendingUnchangedEditAfterCancellingAndEditingAgainSendsTheEdit() async throws {
        // Editing a different message must reset the remembered original content.
        viewModel.context.composerFormattingEnabled = false
        viewModel.process(timelineAction: .setMode(mode: .edit(originalEventOrTransactionID: .eventID("first"), type: .default)))
        viewModel.process(timelineAction: .setText(plainText: "Hello world!", htmlText: nil))
        viewModel.process(viewAction: .cancelEdit)
        
        let mode: ComposerMode = .edit(originalEventOrTransactionID: .eventID("second"), type: .default)
        viewModel.process(timelineAction: .setMode(mode: mode))
        viewModel.process(timelineAction: .setText(plainText: "Something else", htmlText: nil))
        viewModel.context.plainComposerText = .init(string: "Hello world!")
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plainText, _, sentMode, _) = action else { return false }
            return plainText == "Hello world!" && sentMode == mode
        }
        viewModel.process(viewAction: .sendMessage)
        try await deferred.fulfill()
    }
    
    @Test
    func restoreVolatileDraftWhenClearing() async {
        await waitForConfirmation("Volatile draft loaded and cleared", expectedCount: 2) { confirmation in
            draftServiceMock.loadVolatileDraftClosure = {
                defer { confirmation() }
                return .init(plainText: "Hello world",
                             htmlText: nil,
                             draftType: .newMessage)
            }
            draftServiceMock.clearVolatileDraftClosure = {
                confirmation()
            }
            DispatchQueue.main.async {
                self.viewModel.process(timelineAction: .clear)
            }
        }
        #expect(viewModel.context.plainComposerText == NSAttributedString(string: "Hello world"))
    }
    
    @Test
    func restoreVolatileDraftDoubleClear() async {
        await waitForConfirmation("Volatile draft loaded and cleared", expectedCount: 2) { confirmation in
            draftServiceMock.loadVolatileDraftClosure = {
                defer { confirmation() }
                return .init(plainText: "Hello world",
                             htmlText: nil,
                             draftType: .newMessage)
            }
            draftServiceMock.clearVolatileDraftClosure = {
                confirmation()
            }
            DispatchQueue.main.async {
                self.viewModel.process(timelineAction: .clear)
            }
        }
        #expect(viewModel.context.plainComposerText == NSAttributedString(string: "Hello world"))
    }
    
    @Test
    func restoreUserMentionInPlainText() async throws {
        viewModel.context.composerFormattingEnabled = false
        let text = "Hello [TestName](https://matrix.to/#/@test:matrix.org)!"
        viewModel.process(timelineAction: .setText(plainText: text, htmlText: nil))
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            if case .sendMessage = action {
                true
            } else {
                false
            }
        }
        
        viewModel.process(viewAction: .sendMessage)
        guard case let .sendMessage(plainText, _, _, intentionalMentions) = try await deferred.fulfill() else { return }
        #expect(plainText == "Hello [@test:matrix.org](https://matrix.to/#/@test:matrix.org)!")
        #expect(intentionalMentions == IntentionalMentions(userIDs: ["@test:matrix.org"], atRoom: false))
    }
    
    @Test("A user mention restored from a Matrix URI is sent as a mention")
    func restoreUserMentionURIInPlainText() async throws {
        viewModel.context.composerFormattingEnabled = false
        let text = "Hello [TestName](matrix:u/test:matrix.org)!"
        viewModel.process(timelineAction: .setText(plainText: text, htmlText: nil))
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            switch action {
            case let .sendMessage(plainText, _, _, intentionalMentions):
                // As of right now the markdown loses the display name when restored
                return plainText == "Hello [@test:matrix.org](matrix:u/test:matrix.org)!" &&
                    intentionalMentions == IntentionalMentions(userIDs: ["@test:matrix.org"], atRoom: false)
            default:
                return false
            }
        }
        
        viewModel.process(viewAction: .sendMessage)
        try await deferred.fulfill()
    }
    
    @Test
    func restoreAllUsersMentionInPlainText() async throws {
        viewModel.context.composerFormattingEnabled = false
        let text = "Hello @room"
        viewModel.process(timelineAction: .setText(plainText: text, htmlText: nil))
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            switch action {
            case let .sendMessage(plainText, _, _, intentionalMentions):
                return plainText == "Hello @room" &&
                    intentionalMentions == IntentionalMentions(userIDs: [], atRoom: true)
            default:
                return false
            }
        }
        
        viewModel.process(viewAction: .sendMessage)
        try await deferred.fulfill()
    }
    
    @Test
    func restoreMixedMentionsInPlainText() async throws {
        viewModel.context.composerFormattingEnabled = false
        let text = "Hello [User1](https://matrix.to/#/@user1:matrix.org), [User2](https://matrix.to/#/@user2:matrix.org) and @room"
        viewModel.process(timelineAction: .setText(plainText: text, htmlText: nil))
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            if case .sendMessage = action {
                true
            } else {
                false
            }
        }
        
        viewModel.process(viewAction: .sendMessage)
        guard case let .sendMessage(plainText, _, _, intentionalMentions) = try await deferred.fulfill() else { return }
        #expect(plainText == "Hello [@user1:matrix.org](https://matrix.to/#/@user1:matrix.org), [@user2:matrix.org](https://matrix.to/#/@user2:matrix.org) and @room")
        #expect(intentionalMentions == IntentionalMentions(userIDs: ["@user1:matrix.org", "@user2:matrix.org"], atRoom: true))
    }
    
    @Test
    func restoreAmbiguousMention() async throws {
        viewModel.context.composerFormattingEnabled = false
        let text = "Hello [User1](https://matrix.to/#/@roomuser:matrix.org)"
        viewModel.process(timelineAction: .setText(plainText: text, htmlText: nil))
        
        let deferred = deferFulfillment(viewModel.actions) { action in
            if case .sendMessage = action {
                true
            } else {
                false
            }
        }
        
        viewModel.process(viewAction: .sendMessage)
        guard case let .sendMessage(plainText, _, _, intentionalMentions) = try await deferred.fulfill() else { return }
        #expect(plainText == "Hello [@roomuser:matrix.org](https://matrix.to/#/@roomuser:matrix.org)")
        #expect(intentionalMentions == IntentionalMentions(userIDs: ["@roomuser:matrix.org"], atRoom: false))
    }
    
    @Test
    func restoreDoesntOverwriteInitialText() async {
        let sharedText = "Some shared text"
        var draftLoadCalled = false
        setupViewModel(initialText: sharedText) {
            draftLoadCalled = true
            return .success(.init(plainText: "Hello world!",
                                  htmlText: nil,
                                  draftType: .newMessage))
        }
        viewModel.context.composerFormattingEnabled = false
        await viewModel.loadDraft()
        
        #expect(!draftLoadCalled)
        #expect(!viewModel.context.composerFormattingEnabled)
        #expect(viewModel.state.composerMode == .default)
        #expect(viewModel.context.plainComposerText == NSAttributedString(string: sharedText))
    }
    
    // MARK: - Identity Violation
    
    @Test
    func verificationViolationDisablesComposer() async throws {
        let mockCompletionSuggestionService = CompletionSuggestionServiceMock(configuration: .init())
        
        let roomProxyMock = JoinedRoomProxyMock(.init(name: "Test"))
        
        let roomMemberProxyMock = RoomMemberProxyMock(with: .init(userID: "@alice:localhost", membership: .join))
        roomProxyMock.getMemberUserIDClosure = { _ in
            .success(roomMemberProxyMock)
        }
        
        let mockSubject = CurrentValueSubject<[IdentityStatusChange], Never>([])
        roomProxyMock.identityStatusChangesPublisher = mockSubject.asCurrentValuePublisher()
        
        let userSettings = UserSettings.mock()
        
        viewModel = ComposerToolbarViewModel(roomProxy: roomProxyMock,
                                             wysiwygViewModel: wysiwygViewModel,
                                             completionSuggestionService: mockCompletionSuggestionService,
                                             mediaProvider: MediaProviderMock(.init()),
                                             mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                             userSettings: userSettings,
                                             analyticsService: AnalyticsServiceMock(.init()),
                                             composerDraftService: draftServiceMock)
        
        var fulfillment = deferFulfillment(viewModel.context.$viewState, message: "Composer is disabled") { $0.canSend == false }
        mockSubject.send([IdentityStatusChange(userId: "@alice:localhost", changedTo: .verificationViolation)])
        try await fulfillment.fulfill()
        
        fulfillment = deferFulfillment(viewModel.context.$viewState, message: "Composer is enabled") { $0.canSend == true }
        mockSubject.send([IdentityStatusChange(userId: "@alice:localhost", changedTo: .pinned)])
        try await fulfillment.fulfill()
    }
    
    @Test
    func multipleViolation() async throws {
        let mockCompletionSuggestionService = CompletionSuggestionServiceMock(configuration: .init())
        
        let roomProxyMock = JoinedRoomProxyMock(.init(name: "Test"))
        
        let aliceRoomMemberProxyMock = RoomMemberProxyMock(with: .init(userID: "@alice:localhost", membership: .join))
        let bobRoomMemberProxyMock = RoomMemberProxyMock(with: .init(userID: "@bob:localhost", membership: .join))
        
        roomProxyMock.getMemberUserIDClosure = { userId in
            if userId == "@alice:localhost" {
                return .success(aliceRoomMemberProxyMock)
            } else if userId == "@bob:localhost" {
                return .success(bobRoomMemberProxyMock)
            } else {
                return .failure(.sdkError(ClientProxyMockError.generic))
            }
        }
        
        let mockSubject = CurrentValueSubject<[IdentityStatusChange], Never>([])
        
        roomProxyMock.identityStatusChangesPublisher = mockSubject.asCurrentValuePublisher()
        
        let userSettings = UserSettings.mock()
        
        viewModel = ComposerToolbarViewModel(roomProxy: roomProxyMock,
                                             wysiwygViewModel: wysiwygViewModel,
                                             completionSuggestionService: mockCompletionSuggestionService,
                                             mediaProvider: MediaProviderMock(.init()),
                                             mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                             userSettings: userSettings,
                                             analyticsService: AnalyticsServiceMock(.init()),
                                             composerDraftService: draftServiceMock)
        
        var fulfillment = deferFulfillment(viewModel.context.$viewState, message: "Composer is disabled") { $0.canSend == false }
        mockSubject.send([
            IdentityStatusChange(userId: "@alice:localhost", changedTo: .verificationViolation),
            IdentityStatusChange(userId: "@bob:localhost", changedTo: .verificationViolation)
        ])
        try await fulfillment.fulfill()
        
        // There are 2 violations, ensure that resolving the first one is not enough.
        let failure = deferFailure(viewModel.context.$viewState, timeout: .milliseconds(300), message: "Composer should still be disabled") { $0.canSend == true }
        mockSubject.send([IdentityStatusChange(userId: "@alice:localhost", changedTo: .pinned)])
        try await failure.fulfill()
        
        fulfillment = deferFulfillment(viewModel.context.$viewState, message: "Composer is now enabled") { $0.canSend == true }
        mockSubject.send([IdentityStatusChange(userId: "@bob:localhost", changedTo: .pinned)])
        try await fulfillment.fulfill()
    }
    
    @Test
    func pinViolationDoesNotDisableComposer() async throws {
        let mockCompletionSuggestionService = CompletionSuggestionServiceMock(configuration: .init())
        
        let roomProxyMock = JoinedRoomProxyMock(.init(name: "Test"))
        let roomMemberProxyMock = RoomMemberProxyMock(with: .init(userID: "@alice:localhost", membership: .join))
        
        roomProxyMock.getMemberUserIDClosure = { _ in
            .success(roomMemberProxyMock)
        }
        
        roomProxyMock.identityStatusChangesPublisher = CurrentValueSubject([IdentityStatusChange(userId: "@alice:localhost", changedTo: .pinViolation)]).asCurrentValuePublisher()
        let userSettings = UserSettings.mock()
        
        viewModel = ComposerToolbarViewModel(roomProxy: roomProxyMock,
                                             wysiwygViewModel: wysiwygViewModel,
                                             completionSuggestionService: mockCompletionSuggestionService,
                                             mediaProvider: MediaProviderMock(.init()),
                                             mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                             userSettings: userSettings,
                                             analyticsService: AnalyticsServiceMock(.init()),
                                             composerDraftService: draftServiceMock)
        
        let deferred = deferFulfillment(viewModel.context.$viewState, message: "Composer should be enabled") { $0.canSend == true }
        try await deferred.fulfill()
    }
    
    // MARK: - Voice message replies
    
    @Test("Finishing transcription restores the reply before inserting text")
    func transcribedVoiceReply() {
        #expect(viewModel.state.composerMode == .default)
        viewModel.process(timelineAction: .setMode(mode: replyMode))
        viewModel.process(timelineAction: .setMode(mode: .recordVoiceMessage(state: AudioRecorderState())))
        viewModel.process(timelineAction: .setMode(mode: voicePreviewMode(isUploading: true)))
        #expect(viewModel.state.voiceMessageReply == replyMode.reply)
        
        viewModel.process(timelineAction: .setMode(mode: voicePreviewMode(isUploading: false)))
        viewModel.process(timelineAction: .setMode(mode: .default))
        viewModel.process(timelineAction: .setText(plainText: "Recorded transcript", htmlText: nil))
        
        #expect(viewModel.state.composerMode == replyMode)
        #expect(viewModel.state.voiceMessageReply == nil)
    }
    
    @Test
    func voiceMessageIsSentAsReply() {
        viewModel.process(timelineAction: .setMode(mode: replyMode))
        viewModel.process(timelineAction: .setMode(mode: .recordVoiceMessage(state: AudioRecorderState())))
        viewModel.process(timelineAction: .setMode(mode: voicePreviewMode(isUploading: false)))
        
        var sentReplyEventID: String?
        viewModel.actions
            .sink { action in
                if case .voiceMessage(.send(let inReplyToEventID)) = action {
                    sentReplyEventID = inReplyToEventID
                }
            }
            .store(in: &cancellables)
        viewModel.process(viewAction: .sendMessage)
        
        #expect(sentReplyEventID == "testID")
    }
    
    @Test
    func discardingVoiceMessageRestoresReply() {
        viewModel.process(timelineAction: .setMode(mode: replyMode))
        viewModel.process(timelineAction: .setMode(mode: .recordVoiceMessage(state: AudioRecorderState())))
        #expect(viewModel.state.voiceMessageReply == replyMode.reply)
        
        viewModel.process(timelineAction: .setMode(mode: .default))
        #expect(viewModel.state.composerMode == replyMode)
        #expect(viewModel.state.voiceMessageReply == nil)
    }
    
    @Test
    func sendingVoiceMessageClearsReply() {
        viewModel.process(timelineAction: .setMode(mode: replyMode))
        viewModel.process(timelineAction: .setMode(mode: .recordVoiceMessage(state: AudioRecorderState())))
        viewModel.process(timelineAction: .setMode(mode: voicePreviewMode(isUploading: true)))
        
        viewModel.process(timelineAction: .setMode(mode: .default))
        #expect(viewModel.state.composerMode == .default)
        #expect(viewModel.state.voiceMessageReply == nil)
    }
    
    @Test
    func cancellingReplyKeepsVoiceMessage() {
        viewModel.process(timelineAction: .setMode(mode: replyMode))
        let recordMode = ComposerMode.recordVoiceMessage(state: AudioRecorderState())
        viewModel.process(timelineAction: .setMode(mode: recordMode))
        
        viewModel.process(viewAction: .cancelReply)
        #expect(viewModel.state.composerMode == recordMode)
        #expect(viewModel.state.voiceMessageReply == nil)
    }
    
    @Test
    func replyingToAnotherMessageKeepsVoiceMessage() {
        viewModel.process(timelineAction: .setMode(mode: replyMode))
        viewModel.process(timelineAction: .setMode(mode: .recordVoiceMessage(state: AudioRecorderState())))
        let previewMode = voicePreviewMode(isUploading: false)
        viewModel.process(timelineAction: .setMode(mode: previewMode))
        
        let otherReplyMode = ComposerMode.reply(eventID: "otherID", replyDetails: .loading(eventID: "otherID"), isThread: false)
        viewModel.process(timelineAction: .setMode(mode: otherReplyMode))
        #expect(viewModel.state.composerMode == previewMode)
        #expect(viewModel.state.voiceMessageReply == otherReplyMode.reply)
    }
    
    @Test
    func editingWhileComposingVoiceMessageDropsStoredReply() {
        viewModel.process(timelineAction: .setMode(mode: replyMode))
        viewModel.process(timelineAction: .setMode(mode: .recordVoiceMessage(state: AudioRecorderState())))
        
        viewModel.process(timelineAction: .setMode(mode: .edit(originalEventOrTransactionID: .eventID("editID"), type: .default)))
        #expect(viewModel.state.voiceMessageReply == nil)
    }
    
    @Test
    func discardingVoiceMessageDoesNotFocusComposer() {
        viewModel.process(timelineAction: .setMode(mode: replyMode))
        viewModel.process(timelineAction: .setMode(mode: .recordVoiceMessage(state: AudioRecorderState())))
        viewModel.context.composerFocused = false
        
        viewModel.process(timelineAction: .setMode(mode: .default))
        #expect(viewModel.state.composerMode == replyMode)
        #expect(!viewModel.context.composerFocused)
    }
    
    @Test("A restored reply finishes loading while a voice message is recorded")
    func replyLoadingDuringRecording() async throws {
        let loadedReply = TimelineItemReplyDetails.loaded(sender: .init(id: "userID"),
                                                          eventID: "testID",
                                                          eventContent: .message(.text(.init(body: "Reply text"))))
        draftServiceMock.loadDraftClosure = {
            .success(.init(plainText: "", htmlText: nil, draftType: .reply(eventID: "testID")))
        }
        let (replyRelease, continuation) = AsyncStream<Void>.makeStream()
        defer { continuation.finish() }
        let released = deferFulfillment(replyRelease, timeout: .seconds(5)) { true }
        draftServiceMock.getReplyEventIDClosure = { _ in
            _ = try? await released.fulfill()
            return .success(.init(details: loadedReply, isThreaded: false))
        }
        await viewModel.loadDraft()
        
        let recordMode = ComposerMode.recordVoiceMessage(state: AudioRecorderState())
        let deferredReplyLoaded = deferFulfillment(viewModel.context.$viewState) {
            $0.voiceMessageReply == .init(eventID: "testID", replyDetails: loadedReply, isThread: false)
        }
        viewModel.process(timelineAction: .setMode(mode: recordMode))
        continuation.yield()
        
        try await deferredReplyLoaded.fulfill()
        #expect(viewModel.state.composerMode == recordMode)
    }
    
    @Test
    func saveDraftWhileRecordingVoiceMessageKeepsReply() async throws {
        viewModel.context.composerFormattingEnabled = false
        viewModel.process(timelineAction: .setMode(mode: replyMode))
        viewModel.process(timelineAction: .setMode(mode: .recordVoiceMessage(state: AudioRecorderState())))
        
        var capturedDraft: ComposerDraftProxy?
        await waitForConfirmation("Save draft") { confirmation in
            draftServiceMock.saveDraftClosure = { draft in
                capturedDraft = draft
                confirmation()
                return .success(())
            }
            viewModel.saveDraft()
        }
        
        let draft = try #require(capturedDraft)
        #expect(draft.draftType == .reply(eventID: "testID"))
        #expect(!draftServiceMock.clearDraftCalled)
    }
}

private extension ComposerToolbarViewModelTests {
    // MARK: - Helpers
    
    private var replyMode: ComposerMode {
        .reply(eventID: "testID",
               replyDetails: .loaded(sender: .init(id: ""),
                                     eventID: "testID",
                                     eventContent: .message(.text(.init(body: "reply text")))),
               isThread: false)
    }
    
    private func voicePreviewMode(isUploading: Bool) -> ComposerMode {
        .previewVoiceMessage(state: AudioPlayerState(id: .recorderPreview, title: L10n.commonVoiceMessage, duration: 10.0),
                             waveform: .data([1.0]),
                             isUploading: isUploading)
    }
    
    private func collectSentMessages() -> CurrentValueSubject<[ComposerToolbarViewModelAction], Never> {
        let subject = CurrentValueSubject<[ComposerToolbarViewModelAction], Never>([])
        viewModel.actions
            .filter { action in
                guard case .sendMessage = action else { return false }
                return true
            }
            .sink { subject.value.append($0) }
            .store(in: &cancellables)
        return subject
    }
    
    private func setupViewModel(initialText: String? = nil,
                                permalinkType: PermalinkType? = nil,
                                loadDraftClosure: (() async -> Result<ComposerDraftProxy?, ComposerDraftServiceError>)? = nil,
                                emojiProvider: EmojiProviderProtocol? = nil,
                                isEncrypted: Bool = false,
                                nitroTasksEnabled: Bool = false,
                                formattingEnabled: Bool? = true,
                                powerLevelsConfiguration: RoomPowerLevelsProxyMock.Configuration = .init()) {
        wysiwygViewModel = WysiwygComposerViewModel()
        completionSuggestionServiceMock = CompletionSuggestionServiceMock(configuration: .init())
        draftServiceMock = ComposerDraftServiceMock(.init())
        if let loadDraftClosure {
            draftServiceMock.loadDraftClosure = loadDraftClosure
        }
        
        let userSettings = UserSettings.mock()
        appSettings = userSettings.app
        userSettings.app.permalinkType = permalinkType
        
        viewModel = ComposerToolbarViewModel(initialText: initialText,
                                             roomProxy: JoinedRoomProxyMock(.init(isEncrypted: isEncrypted,
                                                                                  powerLevelsConfiguration: powerLevelsConfiguration)),
                                             wysiwygViewModel: wysiwygViewModel,
                                             completionSuggestionService: completionSuggestionServiceMock,
                                             mediaProvider: MediaProviderMock(.init()),
                                             mentionDisplayHelper: ComposerMentionDisplayHelper.mock,
                                             userSettings: userSettings,
                                             analyticsService: AnalyticsServiceMock(.init()),
                                             composerDraftService: draftServiceMock,
                                             emojiProvider: emojiProvider,
                                             nitroTasksEnabled: nitroTasksEnabled)
        if let formattingEnabled {
            viewModel.context.composerFormattingEnabled = formattingEnabled
        }
    }
}

extension ComposerToolbarViewModelTests {
    @Test("Sending a system emoji preserves its text without recording picker usage twice")
    func systemEmojiFromPicker() async throws {
        let emoji = ExpressionPickerItem.emoji("👋")
        let emojiProvider = ComposerTestEmojiProvider(categories: [])
        setupViewModel(emojiProvider: emojiProvider)
        let sent = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plain, _, _, _) = action else { return false }
            return plain == "👋"
        }
        
        viewModel.sendEmoji(emoji)
        
        try await sent.fulfill()
        #expect(emojiProvider.recordedUsages.isEmpty)
    }
    
    @Test("Encrypted-room custom emoji sending waits for media consent")
    func customEmojiMediaConsent() async throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let emoji = try EmojiPickerItem.customImage(.init(shortcode: customEmoji.shortcode,
                                                          body: customEmoji.body,
                                                          mediaSource: MediaSourceProxy(url: customEmoji.imageURL, mimeType: nil)))
        let emojiProvider = ComposerTestEmojiProvider(categories: [])
        setupViewModel(emojiProvider: emojiProvider, isEncrypted: true)
        let alertDeferred = deferFulfillment(viewModel.context.$viewState) { $0.bindings.alertInfo != nil }
        let sent = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(_, html, _, _) = action else { return false }
            return html?.contains("data-mx-emoticon") == true
        }
        
        viewModel.sendEmoji(emoji)
        try await alertDeferred.fulfill()
        #expect(emojiProvider.recordedUsages.isEmpty)
        
        viewModel.context.alertInfo?.secondaryButton?.action?()
        try await sent.fulfill()
        #expect(emojiProvider.recordedUsages.isEmpty)
    }
    
    @Test
    func enablesNitroTaskCreationWithRoomPermissions() {
        setupViewModel(nitroTasksEnabled: true)
        
        #expect(viewModel.context.viewState.canCreateNitroTask)
    }
    
    @Test
    func disablesNitroTaskCreationWithoutRequiredPermissions() {
        setupViewModel(nitroTasksEnabled: true,
                       powerLevelsConfiguration: .init(canUserPin: false))
        
        #expect(!viewModel.context.viewState.canCreateNitroTask)
        
        setupViewModel(nitroTasksEnabled: true,
                       powerLevelsConfiguration: .init(canUserSendMessage: false))
        
        #expect(!viewModel.context.viewState.canCreateNitroTask)
    }
    
    @Test
    func pastesNitroHTMLAsFormattedContent() {
        viewModel.process(viewAction: .pasteRichText(.html("<strong>Hello</strong>", plainText: "Hello")))
        
        #expect(wysiwygViewModel.content.html == "<strong>Hello</strong>")
        #expect(wysiwygViewModel.content.markdown == "__Hello__")
    }
    
    @Test
    func pastesNitroHTMLAsPlainTextWhenFormattingIsDisabled() {
        setupViewModel(formattingEnabled: false)
        viewModel.context.plainComposerText = .init(string: "Hello world")
        viewModel.context.selectedRange = NSRange(location: 6, length: 5)
        
        viewModel.process(viewAction: .pasteRichText(.html("<strong>Nitro</strong>", plainText: "Nitro")))
        
        #expect(viewModel.context.plainComposerText.string == "Hello Nitro")
        #expect(viewModel.context.selectedRange == NSRange(location: 11, length: 0))
        #expect(wysiwygViewModel.content.markdown.isEmpty)
    }
    
    @Test
    func pastesNitroCustomEmojiAndPreservesOriginalMedia() async throws {
        let html = #"Hello <img data-mx-emoticon src="mxc://example.org/meatspin" alt="Meatspin" title="meatspin" height="32" />"#
        viewModel.process(viewAction: .pasteRichText(.html(html, plainText: "Hello :meatspin:")))
        
        #expect(wysiwygViewModel.content.markdown == "Hello :meatspin:")
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(_, sentHTML, _, _) = action else { return false }
            return sentHTML == html
        }
        
        viewModel.process(viewAction: .sendMessage)
        
        try await deferred.fulfill()
    }
    
    @Test
    func pastesNitroMarkdownAsFormattedContent() {
        viewModel.process(viewAction: .pasteRichText(.markdown("__Hello__")))
        
        #expect(wysiwygViewModel.content.html == "<strong>Hello</strong>")
        #expect(wysiwygViewModel.content.markdown == "__Hello__")
    }
    
    @Test
    func pastesNitroMarkdownFencedCodeAsFormattedContent() {
        let markdown = """
        Received webhook data:
        
        ```
        {
          "monitor_id": "5d3cc01479c6d06d5e4af4de337bb84b",
          "monitor_status": "online"
        }
        ```
        """
        
        viewModel.process(viewAction: .pasteRichText(.markdown(markdown)))
        
        #expect(wysiwygViewModel.attributedContent.text.string.contains("Received webhook data:"))
        #expect(wysiwygViewModel.attributedContent.text.string.contains(#""monitor_status": "online""#))
        #expect(wysiwygViewModel.content.html.contains("<pre><code>"))
        #expect(wysiwygViewModel.content.markdown.contains("```"))
    }
    
    @Test
    func fallsBackToPlainTextWhenMarkdownCannotBeParsed() {
        let markdown = "```"
        
        viewModel.process(viewAction: .pasteRichText(.markdown(markdown)))
        
        #expect(wysiwygViewModel.attributedContent.text.string == markdown)
    }
    
    @Test
    func fallsBackToPlainTextWhenAppendingMarkdownThatCannotBeParsed() {
        let existingText = "Existing text"
        let markdown = "```"
        wysiwygViewModel.setMarkdownContent(existingText)
        wysiwygViewModel.select(range: .init(location: existingText.utf16.count, length: 0))
        
        viewModel.process(viewAction: .pasteRichText(.markdown(markdown)))
        
        #expect(wysiwygViewModel.attributedContent.text.string == existingText + markdown)
    }
    
    @Test
    func pastesNitroPlainTextWithoutInterpretingMarkdown() {
        viewModel.process(viewAction: .pasteRichText(.plainText("__Hello__")))
        
        #expect(wysiwygViewModel.content.html == "__Hello__")
    }
    
    @Test
    func resolvesRichPasteProviderInViewModel() async throws {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.html.identifier, visibility: .all) { completion in
            completion(Data("<strong>Hello</strong>".utf8), nil)
            return nil
        }
        provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .all) { completion in
            completion(Data("Hello".utf8), nil)
            return nil
        }
        let pasted = deferFulfillment(wysiwygViewModel.$attributedContent) { content in
            content.text.string == "Hello"
        }
        
        viewModel.process(viewAction: .pasteRichTextProvider(provider))
        
        try await pasted.fulfill()
        #expect(wysiwygViewModel.content.markdown == "__Hello__")
    }
    
    @Test
    func resolvesMailDivHTMLProviderInViewModel() async throws {
        let html = """
        <div style="font-family: Aptos; font-size: 12pt">Excellent, thanks Ludek</div>\
        <div style="font-family: Aptos; font-size: 12pt"><br></div>\
        <div style="font-family: Aptos; font-size: 12pt">Best wishes</div>
        """
        let plainText = "Excellent, thanks Ludek\n\nBest wishes"
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.html.identifier, visibility: .all) { completion in
            completion(Data(html.utf8), nil)
            return nil
        }
        provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .all) { completion in
            completion(Data(plainText.utf8), nil)
            return nil
        }
        let pasted = deferFulfillment(wysiwygViewModel.$attributedContent) { content in
            content.text.string.contains("Excellent, thanks Ludek") && content.text.string.contains("Best wishes")
        }
        
        viewModel.process(viewAction: .pasteRichTextProvider(provider))
        
        try await pasted.fulfill()
        #expect(!wysiwygViewModel.content.html.localizedCaseInsensitiveContains("<div"))
        #expect(wysiwygViewModel.content.markdown == plainText)
    }
    
    @Test
    func preservesMailDivFormattingInViewModel() async throws {
        let html = #"<div style="font-weight: 700; font-style: italic">Formatted</div><div>Plain</div>"#
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.html.identifier, visibility: .all) { completion in
            completion(Data(html.utf8), nil)
            return nil
        }
        provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .all) { completion in
            completion(Data("Formatted\nPlain".utf8), nil)
            return nil
        }
        let pasted = deferFulfillment(wysiwygViewModel.$attributedContent) { content in
            content.text.string.contains("Formatted") && content.text.string.contains("Plain")
        }
        
        viewModel.process(viewAction: .pasteRichTextProvider(provider))
        
        try await pasted.fulfill()
        #expect(wysiwygViewModel.content.markdown == "__*Formatted*__\nPlain")
    }
    
    @Test
    func resolvesNotesPlainTextProviderInViewModel() async throws {
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: "com.apple.webarchive", visibility: .all) { completion in
            completion(Data("webarchive".utf8), nil)
            return nil
        }
        provider.registerDataRepresentation(forTypeIdentifier: UTType.utf8PlainText.identifier, visibility: .all) { completion in
            completion(Data("Hello from Notes".utf8), nil)
            return nil
        }
        let pasted = deferFulfillment(wysiwygViewModel.$attributedContent) { content in
            content.text.string == "Hello from Notes"
        }
        
        viewModel.process(viewAction: .pasteRichTextProvider(provider))
        
        try await pasted.fulfill()
        #expect(wysiwygViewModel.content.html == "Hello from Notes")
    }
    
    @Test
    func disablesComposerWhileResolvingCustomEmojis() async throws {
        let customEmoji = try CustomEmoji(shortcode: "meatspin",
                                          body: "Meatspin",
                                          imageURL: #require(URL(string: "mxc://example.org/meatspin")))
        let emojiItem = NitroComposerEmoji(label: "Meatspin",
                                           unicode: ":meatspin:",
                                           keywords: [],
                                           shortcodes: ["meatspin"],
                                           customEmoji: customEmoji)
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        let emojiProvider = ComposerTestEmojiProvider(categories: [.init(id: "custom", emojis: [emojiItem])],
                                                      cacheLoaded: false) {
            for await _ in stream {
                break
            }
            return [.init(id: "custom", emojis: [emojiItem])]
        }
        setupViewModel(emojiProvider: emojiProvider)
        wysiwygViewModel.setMarkdownContent("Hello :meatspin:")
        let deferred = deferFulfillment(viewModel.actions) { action in
            guard case let .sendMessage(plain, html, _, _) = action else { return false }
            return plain == "Hello :meatspin:" && html?.contains("data-mx-emoticon") == true
        }
        
        viewModel.context.send(viewAction: .sendMessage)
        
        #expect(viewModel.context.viewState.isResolvingCustomEmojis)
        #expect(viewModel.context.viewState.sendButtonDisabled)
        continuation.yield()
        continuation.finish()
        try await deferred.fulfill()
        #expect(!viewModel.context.viewState.isResolvingCustomEmojis)
    }
}

private extension NSAttributedString {
    func containsAttribute(_ key: Key, matching predicate: (Any) -> Bool) -> Bool {
        var containsMatch = false
        enumerateAttribute(key, in: NSRange(location: 0, length: length)) { value, _, stop in
            guard let value, predicate(value) else { return }
            containsMatch = true
            stop.pointee = true
        }
        return containsMatch
    }
}

private final class ComposerTestEmojiProvider: EmojiProviderProtocol, NitroComposerEmojiSource {
    private let emojiCategories: [ComposerTestEmojiCategory]
    private let cacheLoaded: Bool
    private let categoriesClosure: (() async -> [ComposerTestEmojiCategory])?
    private let usageRecordedSubject = PassthroughSubject<Void, Never>()
    private(set) var categoryRequests = 0
    private(set) var recordedUsages = [(emoji: String, shortcode: String?)]()
    
    var usageRecordedPublisher: AnyPublisher<Void, Never> {
        usageRecordedSubject.eraseToAnyPublisher()
    }
    
    init(categories: [ComposerTestEmojiCategory],
         cacheLoaded: Bool = true,
         categoriesClosure: (() async -> [ComposerTestEmojiCategory])? = nil) {
        emojiCategories = categories
        self.cacheLoaded = cacheLoaded
        self.categoriesClosure = categoriesClosure
    }
    
    func loadedCategories() async -> [ComposerTestEmojiCategory] {
        categoryRequests += 1
        if let categoriesClosure {
            return await categoriesClosure()
        }
        return emojiCategories
    }
    
    var customEmojiLoadFailed: Bool {
        false
    }
    
    var availableCustomEmojis: [CustomEmoji] {
        guard cacheLoaded else { return [] }
        return emojiCategories.flatMap(\.emojis).compactMap(\.customEmoji)
    }
    
    func frequentlyUsedSystemEmojis() -> [String] {
        []
    }
    
    func markEmojiAsFrequentlyUsed(_ emoji: String) {
        recordedUsages.append((emoji, nil))
        usageRecordedSubject.send()
    }
}

private extension ComposerTestEmojiProvider {
    func categories(searchString: String?) async -> [EmojiCategory] {
        await loadedCategories().map { category in
            .init(id: category.id, emojis: category.emojis.filter { $0.customEmoji == nil }.map {
                .init(label: $0.label, unicode: $0.unicode, keywords: $0.keywords, shortcodes: $0.shortcodes)
            })
        }
    }
    
    func customEmojis() async -> [CustomEmoji] {
        await loadedCategories().flatMap(\.emojis).compactMap(\.customEmoji)
    }
}

private struct ComposerTestEmojiCategory {
    let id: String
    let emojis: [NitroComposerEmoji]
}
