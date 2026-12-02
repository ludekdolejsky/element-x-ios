//
// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import LRUCache
import MatrixRustSDK
import SwiftSoup
import Synchronization
import UIKit

nonisolated protocol MentionBuilderProtocol: Sendable {
    func handleUserMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, userID: String, userDisplayName: String?)
    func handleRoomIDMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, roomID: String)
    func handleRoomAliasMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, roomAlias: String, roomDisplayName: String?)
    func handleEventOnRoomAliasMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, eventID: String, roomAlias: String)
    func handleEventOnRoomIDMention(for attributedString: NSMutableAttributedString, in range: NSRange, url: URL, eventID: String, roomID: String)
    func handleAllUsersMention(for attributedString: NSMutableAttributedString, in range: NSRange)
}

nonisolated extension NSAttributedString.Key {
    static let MatrixBlockquote: NSAttributedString.Key = .init(rawValue: BlockquoteAttribute.name)
    static let MatrixDetails: NSAttributedString.Key = .init(rawValue: DetailsAttribute.name)
    static let MatrixUserID: NSAttributedString.Key = .init(rawValue: UserIDAttribute.name)
    static let MatrixUserDisplayName: NSAttributedString.Key = .init(rawValue: UserDisplayNameAttribute.name)
    static let MatrixRoomDisplayName: NSAttributedString.Key = .init(rawValue: RoomDisplayNameAttribute.name)
    static let MatrixRoomID: NSAttributedString.Key = .init(rawValue: RoomIDAttribute.name)
    static let MatrixRoomAlias: NSAttributedString.Key = .init(rawValue: RoomAliasAttribute.name)
    static let MatrixEventOnRoomID: NSAttributedString.Key = .init(rawValue: EventOnRoomIDAttribute.name)
    static let MatrixEventOnRoomAlias: NSAttributedString.Key = .init(rawValue: EventOnRoomAliasAttribute.name)
    static let MatrixAllUsersMention: NSAttributedString.Key = .init(rawValue: AllUsersMentionAttribute.name)
    static let CodeBlock: NSAttributedString.Key = .init(rawValue: CodeBlockAttribute.name)
    static let InlineCode: NSAttributedString.Key = .init(rawValue: InlineCodeAttribute.name)
    static let MatrixTable: NSAttributedString.Key = .init(rawValue: TableAttribute.name)
    static let MatrixEmoticon: NSAttributedString.Key = .init(rawValue: EmoticonAttribute.name)
}

nonisolated struct AttributedStringBuilder: AttributedStringBuilderProtocol {
    private static let defaultKey = "default"
    
    private let cacheKey: String
    private let mentionBuilder: MentionBuilderProtocol
    /// Whether custom emoticons are rendered as images, which requires a text view that supports
    /// attachments. When `false` they are shown using their fallback text instead (e.g. `:wave:`).
    private let rendersEmoticonsAsImages: Bool
    
    private static let attributeMSC4286 = "msc4286-external-payment-details"
    /// Tags whose content already ends in a newline.
    private static let lineTerminatingTags: Set = ["p", "div", "h1", "h2", "h3", "h4", "h5", "h6", "hr", "ul", "ol", "li", "table"]
    private static let caches = Mutex<[String: LRUCache<String, AttributedString>]>([:])
    
    static func invalidateCaches() {
        caches.withLock { $0.removeAll() }
    }
    
    init(cacheKey: String = defaultKey, mentionBuilder: MentionBuilderProtocol, rendersEmoticonsAsImages: Bool = true) {
        // Emoticons are baked into the cached strings so builders that differ only by this flag mustn't share them.
        self.cacheKey = rendersEmoticonsAsImages ? cacheKey : "\(cacheKey)-plainEmoticons"
        self.mentionBuilder = mentionBuilder
        self.rendersEmoticonsAsImages = rendersEmoticonsAsImages
    }
    
    func fromPlain(_ string: String?) -> AttributedString? {
        guard let string else {
            return nil
        }
        
        if let cached = Self.cachedValue(forKey: string, cacheKey: cacheKey) {
            return cached
        }
        
        let mutableAttributedString = NSMutableAttributedString(string: string)
        addLinksAndMentions(mutableAttributedString)
        addMatrixEntityPermalinkAttributesTo(mutableAttributedString)
        
        let result = try? AttributedString(mutableAttributedString, including: \.elementX)
        Self.cacheValue(result, forKey: string, cacheKey: cacheKey)
        
        return result
    }
    
    /// Do not use the default HTML renderer of NSAttributedString because this method
    /// runs on the UI thread which we want to avoid because renderHTMLString is called
    /// most of the time from a background thread.
    func fromHTML(_ htmlString: String?, customEmojiFallbackBody: String?) -> AttributedString? {
        guard let originalHTMLString = htmlString else {
            return nil
        }
        
        let valueCacheKey = if let customEmojiFallbackBody {
            "1:\(originalHTMLString.utf8.count):\(originalHTMLString)\(customEmojiFallbackBody)"
        } else {
            "0:\(originalHTMLString)"
        }
        if let cached = Self.cachedValue(forKey: valueCacheKey, cacheKey: cacheKey) {
            return cached
        }
        
        let htmlString = originalHTMLString.replacingHtmlBreaksOccurrences()
        
        let doc = try? SwiftSoup.parseBodyFragment(htmlString)
        
        guard let body = doc?.body() else {
            return nil
        }
        
        #if IS_MAIN_APP
        restoreSanitizedCustomEmojiMarkers(in: body, fallbackBody: customEmojiFallbackBody)
        #endif
        
        var listIndex = 1
        let mutableAttributedString = attributedString(element: body, documentBody: body, preserveFormatting: false, listTag: nil, listIndex: &listIndex, indentLevel: 0)
        postProcessHTMLAttributedString(mutableAttributedString)
        
        let result = try? AttributedString(mutableAttributedString, including: \.elementX)
        Self.cacheValue(result, forKey: valueCacheKey, cacheKey: cacheKey)
        
        return result
    }
    
    // MARK: - Private
    
    #if IS_MAIN_APP
    private func restoreSanitizedCustomEmojiMarkers(in body: Element, fallbackBody: String?) {
        guard let fallbackBody else { return }
        
        guard let images = try? body.select("img") else {
            return
        }
        var remainingShortcodes = [String: Int]()
        
        for image in images where !image.hasAttr("data-mx-emoticon") {
            guard let source = try? image.attr("src"),
                  let url = URL(string: source),
                  url.scheme == "mxc",
                  url.host != nil,
                  let title = try? image.attr("title"),
                  let shortcode = customEmojiShortcode(from: title, fallbackBody: fallbackBody) else {
                continue
            }
            if remainingShortcodes[shortcode] == nil {
                remainingShortcodes[shortcode] = nonOverlappingOccurrences(of: ":\(shortcode):", in: fallbackBody)
            }
            guard remainingShortcodes[shortcode, default: 0] > 0 else { continue }
            
            _ = try? image.attr("data-mx-emoticon", "")
            remainingShortcodes[shortcode, default: 0] -= 1
        }
    }
    
    private func customEmojiShortcode(from title: String, fallbackBody: String) -> String? {
        var candidates = [title]
        if title.hasPrefix(":"), title.hasSuffix(":"), title.count > 2 {
            candidates.insert(String(title.dropFirst().dropLast()), at: 0)
        }
        return candidates.first { !$0.isEmpty && fallbackBody.contains(":\($0):") }
    }
    
    private func nonOverlappingOccurrences(of token: String, in string: String) -> Int {
        var count = 0
        var searchRange = string.startIndex..<string.endIndex
        while let match = string.range(of: token, range: searchRange) {
            count += 1
            searchRange = match.upperBound..<string.endIndex
        }
        return count
    }
    #endif
    
    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func attributedString(element: Element,
                          documentBody: Element,
                          preserveFormatting: Bool,
                          listTag: String?,
                          listIndex: inout Int,
                          indentLevel: Int) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        
        for node in element.getChildNodes() {
            if let textNode = node as? TextNode {
                // Markdown generated HTML separates block elements and list items with newlines.
                // SwiftSoup normalises those whitespace only nodes into stray spaces which misindent
                // the following line, whereas HTML rendering collapses them away entirely.
                if !preserveFormatting, textNode.isBlank(),
                   Self.isLineTerminating(node.previousSibling()) || Self.isLineTerminating(node.nextSibling()) {
                    continue
                }
                
                // If this node is plain text append the whitespace normalised version
                if node.parent() == documentBody {
                    result.append(NSAttributedString(string: textNode.text()))
                    continue
                }
                
                var text = preserveFormatting ? textNode.getWholeText() : textNode.text()
                
                // There seem to be sibling TextNodes following every </br> tag that
                // contain one single space character which we don't want as it
                // breaks line head indents.
                if (node.previousSibling() as? Element)?.tagName() == "br" {
                    text.trimPrefix(" ")
                }
                
                result.append(NSAttributedString(string: text))
                continue
            }
            
            guard let childElement = node as? Element else {
                continue
            }
            
            let tag = childElement.tagName().lowercased()
            if !preserveFormatting, ["span", "div"].contains(tag), childElement.hasAttr("data-mx-maths") {
                let latex = (try? childElement.attr("data-mx-maths")) ?? ""
                let fallback = (try? childElement.text()) ?? ""
                let content = NSMutableAttributedString(string: fallback.isEmpty ? latex : fallback)
                if let expression = NitroMathExpression(latex: latex, isBlock: tag == "div"), content.length > 0 {
                    let range = NSRange(location: 0, length: content.length)
                    content.addAttribute(.init(MathAttribute.name), value: expression, range: range)
                    if expression.isBlock {
                        content.addAttribute(.init(MathBlockAttribute.name), value: true, range: range)
                    }
                }
                if tag == "div", result.length > 0, !result.string.hasSuffix("\n") {
                    result.append(NSAttributedString(string: "\n"))
                }
                result.append(content)
                if tag == "div" {
                    result.append(NSAttributedString(string: "\n"))
                }
                continue
            }
            var content = NSMutableAttributedString()
            var childIndex = 1
            
            let fontPointSize = UIFont.preferredFont(forTextStyle: .body).pointSize
            
            switch tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let level = max(3, Int(String(tag.dropFirst())) ?? 1)
                let size: CGFloat = fontPointSize + CGFloat(6 - level) * 2
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.append(NSAttributedString(string: "\n"))
                content.setFontPreservingSymbolicTraits(UIFont.boldSystemFont(ofSize: size))
                
            case "p", "div":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.append(NSAttributedString(string: "\n"))
                
            case "br":
                content = NSMutableAttributedString(string: "\n")
                
            case "b", "strong":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.setFontPreservingSymbolicTraits(UIFont.boldSystemFont(ofSize: fontPointSize))
                
            case "i", "em":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.setFontPreservingSymbolicTraits(UIFont.italicSystemFont(ofSize: fontPointSize))
                
            case "u":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: content.length))
                
            case "s", "del", "strike":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: NSRange(location: 0, length: content.length))
                
            case "sup":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.baselineOffset, value: 6, range: NSRange(location: 0, length: content.length))
                content.setFontPreservingSymbolicTraits(UIFont.systemFont(ofSize: fontPointSize * 0.7))
                
            case "sub":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.baselineOffset, value: -4, range: NSRange(location: 0, length: content.length))
                content.setFontPreservingSymbolicTraits(UIFont.systemFont(ofSize: fontPointSize * 0.7))
                
            case "blockquote":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                content.addAttribute(.MatrixBlockquote, value: true, range: NSRange(location: 0, length: content.length))
                
            case "details":
                // Pull the summary out of the tree so that it isn't rendered inline with the content,
                // it is used as the title of the collapsed component instead.
                let summaryElement = childElement.getChildNodes()
                    .lazy
                    .compactMap { $0 as? Element }
                    .first { $0.tagName().lowercased() == "summary" }
                let summary = summaryElement.flatMap { try? $0.text() } ?? ""
                try? summaryElement?.remove()
                
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                
                // Browsers fall back to a default title when the summary is missing, match them.
                let title = summary.isEmpty ? L10n.a11yViewDetails : summary
                content.addAttribute(.MatrixDetails, value: title, range: NSRange(location: 0, length: content.length))
                
            case "code", "pre":
                let isCodeBlock = tag == "pre"
                
                let preserveFormatting = preserveFormatting || isCodeBlock
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                
                let fontPointSize = fontPointSize * 0.9 // Intentionally shrink code blocks by 10%
                content.setFontPreservingSymbolicTraits(UIFont.monospacedSystemFont(ofSize: fontPointSize, weight: .regular))
                
                if isCodeBlock {
                    content.addAttribute(.CodeBlock, value: true, range: NSRange(location: 0, length: content.length))
                    // The scroll view provides the background colour for code blocks.
                } else {
                    content.addAttribute(.InlineCode, value: true, range: NSRange(location: 0, length: content.length))
                    // But inline code is (obviously) inline so it's much easier to set the background colour here.
                    content.addAttribute(.backgroundColor, value: UIColor.compound._bgCodeBlock as Any, range: NSRange(location: 0, length: content.length))
                }
                
                // Don't allow identifiers or links in code.
                content.removeAttribute(.MatrixRoomID, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixRoomAlias, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixUserID, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixEventOnRoomID, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixEventOnRoomAlias, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.MatrixAllUsersMention, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.link, range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.init(MathAttribute.name), range: NSRange(location: 0, length: content.length))
                content.removeAttribute(.init(MathBlockAttribute.name), range: NSRange(location: 0, length: content.length))
                
            case "hr":
                content = NSMutableAttributedString(string: "\n")
                
            case "a":
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                if let href = try? childElement.attr("href"), let url = URL(string: href) {
                    content.addAttribute(.link, value: url, range: NSRange(location: 0, length: content.length))
                }
                
            case "span":
                if childElement.dataset()[Self.attributeMSC4286] == nil {
                    content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
                }
                
            case "ul", "ol":
                var listIndex = 1
                if let startAttribute = try? childElement.attr("start"), let startIndex = Int(startAttribute) {
                    listIndex = startIndex
                }
                
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: tag, listIndex: &listIndex, indentLevel: indentLevel + 1)
                
                if indentLevel > 0 || !element.ownText().isEmpty {
                    content.insert(NSAttributedString("\n"), at: 0)
                }
                
            case "li":
                var bullet = String(repeating: "  ", count: indentLevel)
                if listTag == "ol" {
                    bullet += "\(listIndex). "
                    listIndex += 1
                } else {
                    bullet += "• "
                }
                
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel + 1)
                content.insert(NSAttributedString(string: bullet), at: 0)
                if !(content.string.last?.isNewline ?? false) {
                    content.append(NSAttributedString(string: "\n"))
                }
                
            case "img":
                let alt = (try? childElement.attr("alt")).flatMap { $0.isEmpty ? nil : $0 }
                if childElement.hasAttr("data-mx-emoticon"),
                   let source = try? childElement.attr("src"),
                   source.hasPrefix("mxc://"),
                   let url = URL(string: source) {
                    content = NSMutableAttributedString(string: alt ?? "[img]", attributes: [.MatrixEmoticon: EmoticonAttribute.Value(url: url)])
                } else {
                    content = NSMutableAttributedString(string: alt.map { "[img: \($0)]" } ?? "[img]")
                }
                
            case "table":
                if let table = parseTable(from: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting) {
                    let placeholder = NSMutableAttributedString(string: table.accessibilityLabel)
                    placeholder.addAttribute(.MatrixTable, value: table, range: NSRange(location: 0, length: placeholder.length))
                    content = placeholder
                }
                
            case "thead", "tbody", "tfoot", "caption":
                break
                
            default:
                content = attributedString(element: childElement, documentBody: documentBody, preserveFormatting: preserveFormatting, listTag: listTag, listIndex: &childIndex, indentLevel: indentLevel)
            }
            
            result.append(content)
        }
        
        return result
    }
    
    // MARK: - Table Parsing
    
    private func parseTable(from tableElement: Element,
                            documentBody: Element,
                            preserveFormatting: Bool) -> TableAttribute.Value? {
        var headerRows = [TableAttribute.Row]()
        var bodyRows = [TableAttribute.Row]()
        var caption: AttributedString?
        
        for child in tableElement.children() {
            switch child.tagName().lowercased() {
            case "thead":
                headerRows.append(contentsOf: parseTableRows(from: child,
                                                             documentBody: documentBody,
                                                             preserveFormatting: preserveFormatting))
            case "tbody", "tfoot":
                bodyRows.append(contentsOf: parseTableRows(from: child,
                                                           documentBody: documentBody,
                                                           preserveFormatting: preserveFormatting))
            case "tr":
                bodyRows.append(parseTableRow(from: child,
                                              documentBody: documentBody,
                                              preserveFormatting: preserveFormatting))
            case "caption":
                caption = parseTableContent(from: child,
                                            documentBody: documentBody,
                                            preserveFormatting: preserveFormatting)
            default:
                break
            }
        }
        
        guard caption != nil || !headerRows.isEmpty || !bodyRows.isEmpty else { return nil }
        
        return .init(caption: caption, headerRows: headerRows, bodyRows: bodyRows)
    }
    
    private func parseTableRows(from element: Element,
                                documentBody: Element,
                                preserveFormatting: Bool) -> [TableAttribute.Row] {
        element.children().compactMap { child in
            guard child.tagName().lowercased() == "tr" else { return nil }
            return parseTableRow(from: child,
                                 documentBody: documentBody,
                                 preserveFormatting: preserveFormatting)
        }
    }
    
    private func parseTableRow(from rowElement: Element,
                               documentBody: Element,
                               preserveFormatting: Bool) -> TableAttribute.Row {
        let cells = rowElement.children().compactMap { child -> TableAttribute.Cell? in
            let tag = child.tagName().lowercased()
            guard tag == "td" || tag == "th" else { return nil }
            
            let alignment: TableAttribute.CellAlignment = switch (try? child.attr("align"))?.lowercased() {
            case "center": .center
            case "right": .right
            default: .left
            }
            
            let content = parseTableContent(from: child,
                                            documentBody: documentBody,
                                            preserveFormatting: preserveFormatting,
                                            makeBold: tag == "th")
            return .init(content: content, alignment: alignment, isHeader: tag == "th")
        }
        
        return .init(cells: cells)
    }
    
    private func parseTableContent(from element: Element,
                                   documentBody: Element,
                                   preserveFormatting: Bool,
                                   makeBold: Bool = false) -> AttributedString {
        var childIndex = 1
        let mutableContent = attributedString(element: element,
                                              documentBody: documentBody,
                                              preserveFormatting: preserveFormatting,
                                              listTag: nil,
                                              listIndex: &childIndex,
                                              indentLevel: 0)
        if makeBold {
            let fontPointSize = UIFont.preferredFont(forTextStyle: .body).pointSize
            mutableContent.setFontPreservingSymbolicTraits(UIFont.boldSystemFont(ofSize: fontPointSize))
        }
        postProcessHTMLAttributedString(mutableContent)
        
        return (try? AttributedString(mutableContent, including: \.elementX)) ?? AttributedString(mutableContent.string)
    }
    
    private func postProcessHTMLAttributedString(_ attributedString: NSMutableAttributedString) {
        detectPhishingAttempts(attributedString)
        addLinksAndMentions(attributedString)
        addMatrixEntityPermalinkAttributesTo(attributedString)
        removeParsingArtefacts(attributedString)
        addEmoticons(attributedString)
    }
    
    private static func isLineTerminating(_ node: Node?) -> Bool {
        guard let element = node as? Element else {
            return false
        }
        
        return lineTerminatingTags.contains(element.tagName().lowercased())
    }
    
    private static func cacheValue(_ value: AttributedString?, forKey key: String, cacheKey: String) {
        caches.withLock { caches in
            if caches[cacheKey] == nil {
                caches[cacheKey] = LRUCache<String, AttributedString>(countLimit: 1000)
            }
            
            caches[cacheKey]?.setValue(value, forKey: key)
        }
    }
    
    private static func cachedValue(forKey key: String, cacheKey: String) -> AttributedString? {
        caches.withLock { $0[cacheKey]?.value(forKey: key) }
    }
    
    // swiftlint:disable:next cyclomatic_complexity
    private func addLinksAndMentions(_ attributedString: NSMutableAttributedString) {
        let string = attributedString.string
        
        // Event identifiers and room aliases and identifiers detected in plain text are techincally incomplete
        // without via parameters and we won't bother detecting them
        
        var matches: [TextParsingMatch] = MatrixEntityRegex.userIdentifierRegex.matches(in: string).compactMap { match in
            guard let matchRange = Range(match.range, in: string) else {
                return nil
            }
            
            let identifier = String(string[matchRange])
            
            return TextParsingMatch(type: .userID(identifier: identifier), range: match.range)
        }
        
        matches.append(contentsOf: MatrixEntityRegex.roomAliasRegex.matches(in: string).compactMap { match in
            guard let matchRange = Range(match.range, in: string) else {
                return nil
            }
            
            let alias = String(string[matchRange])
            
            return TextParsingMatch(type: .roomAlias(alias: alias), range: match.range)
        })
        
        matches.append(contentsOf: MatrixEntityRegex.uriRegex.matches(in: string).compactMap { match in
            guard let matchRange = Range(match.range, in: string) else {
                return nil
            }
            
            let uri = String(string[matchRange])
            
            return TextParsingMatch(type: .matrixURI(uri: uri), range: match.range)
        })
        
        matches.append(contentsOf: MatrixEntityRegex.linkRegex.matches(in: string).compactMap { match in
            guard let matchRange = Range(match.range, in: string), let url = match.url else {
                return nil
            }
            
            // If the NSDataDetector found a hyperlink then sanitise it
            if url.scheme?.contains("http") ?? false {
                // Use the underlying string so it gets an `https` scheme if it didn't have any
                return TextParsingMatch(type: .link(urlString: String(string[matchRange]).asSanitizedLink), range: match.range)
            } else { // otherwise use it as it is e.g. mailto: (https://github.com/element-hq/element-x-ios/issues/4913)
                return TextParsingMatch(type: .link(urlString: url.absoluteString), range: match.range)
            }
        })
        
        matches.append(contentsOf: MatrixEntityRegex.allUsersRegex.matches(in: attributedString.string).map { match in
            TextParsingMatch(type: .atRoom, range: match.range)
        })
        
        guard !matches.isEmpty else {
            return
        }
        
        // Sort the links by length so the longest one always takes priority
        matches.sorted { $0.range.length > $1.range.length }.forEach { [attributedString] match in
            // Don't highlight links within codeblocks
            let isCode = attributedString.attribute(.CodeBlock, at: match.range.location, effectiveRange: nil) != nil
                || attributedString.attribute(.InlineCode, at: match.range.location, effectiveRange: nil) != nil
            if isCode {
                return
            }
            
            var hasLink = false
            attributedString.enumerateAttribute(.link, in: match.range, options: []) { value, _, stop in
                if value != nil, !isCode {
                    hasLink = true
                    stop.pointee = true
                }
            }
            
            if hasLink {
                return
            }
            
            switch match.type {
            case .atRoom:
                attributedString.addAttribute(.MatrixAllUsersMention, value: true, range: match.range)
            case .roomAlias(let alias):
                if let urlString = try? matrixToRoomAliasPermalink(roomAlias: alias),
                   let url = URL(string: urlString) {
                    attributedString.addAttribute(.link, value: url, range: match.range)
                }
            case .matrixURI(let uri):
                if let url = URL(string: uri) {
                    attributedString.addAttribute(.link, value: url, range: match.range)
                }
            case .userID, .link:
                if let url = match.link {
                    attributedString.addAttribute(.link, value: url, range: match.range)
                }
            }
        }
    }
    
    func addMatrixEntityPermalinkAttributesTo(_ attributedString: NSMutableAttributedString) {
        attributedString.enumerateAttribute(.link, in: .init(location: 0, length: attributedString.length), options: []) { value, range, _ in
            if value != nil,
               let url = value as? URL,
               let matrixEntity = parseMatrixEntityFrom(uri: url.absoluteString) {
                switch matrixEntity.id {
                case .user(let userID):
                    mentionBuilder.handleUserMention(for: attributedString, in: range, url: url, userID: userID, userDisplayName: nil)
                case .room(let roomID):
                    mentionBuilder.handleRoomIDMention(for: attributedString, in: range, url: url, roomID: roomID)
                case .roomAlias(let alias):
                    mentionBuilder.handleRoomAliasMention(for: attributedString, in: range, url: url, roomAlias: alias, roomDisplayName: nil)
                case .eventOnRoomId(let roomID, let eventID):
                    mentionBuilder.handleEventOnRoomIDMention(for: attributedString, in: range, url: url, eventID: eventID, roomID: roomID)
                case .eventOnRoomAlias(let alias, let eventID):
                    mentionBuilder.handleEventOnRoomAliasMention(for: attributedString, in: range, url: url, eventID: eventID, roomAlias: alias)
                }
            }
        }
        
        attributedString.enumerateAttribute(.MatrixAllUsersMention, in: .init(location: 0, length: attributedString.length), options: []) { value, range, _ in
            if let value = value as? Bool,
               value {
                mentionBuilder.handleAllUsersMention(for: attributedString, in: range)
            }
        }
    }
    
    private func detectPhishingAttempts(_ attributedString: NSMutableAttributedString) {
        attributedString.enumerateAttribute(.link, in: .init(location: 0, length: attributedString.length), options: []) { value, range, _ in
            guard value != nil, let internalURL = value as? URL else {
                return
            }
            let displayString = attributedString.attributedSubstring(from: range).string
            
            guard PhishingDetector.isPhishingAttempt(displayString: displayString, internalURL: internalURL) else {
                return
            }
            handlePhishingAttempt(for: attributedString, in: range, internalURL: internalURL, displayString: displayString)
        }
    }
    
    private func handlePhishingAttempt(for attributedString: NSMutableAttributedString,
                                       in range: NSRange,
                                       internalURL: URL,
                                       displayString: String) {
        // Let's remove the existing link attribute
        attributedString.removeAttribute(.link, range: range)
        
        var urlComponents = URLComponents()
        urlComponents.scheme = URL.confirmationScheme
        urlComponents.host = ""
        let parameters = ConfirmURLParameters(internalURL: internalURL, displayString: displayString)
        urlComponents.queryItems = parameters.urlQueryItems
        
        guard let finalURL = urlComponents.url else {
            return
        }
        
        attributedString.addAttribute(.link, value: finalURL, range: range)
    }
    
    /// Replaces the fallback text of custom emoticons with image attachments.
    ///
    /// Must be called after the fonts are applied, as the images are sized to match the surrounding text.
    private func addEmoticons(_ attributedString: NSMutableAttributedString) {
        attributedString.enumerateAttribute(.MatrixEmoticon,
                                            in: NSRange(location: 0, length: attributedString.length),
                                            options: .reverse) { value, range, _ in
            guard let emoticon = value as? EmoticonAttribute.Value else { return }
            attributedString.removeAttribute(.MatrixEmoticon, range: range)
            
            guard rendersEmoticonsAsImages else { return }
            
            let attributes = attributedString.attributes(at: range.location, effectiveRange: nil)
            let font = attributes[.font] as? UIFont ?? .preferredFont(forTextStyle: .body)
            let fallbackText = attributedString.attributedSubstring(from: range).string
            let emoticonString = NSMutableAttributedString(attachment: EmoticonTextAttachment(url: emoticon.url, fallbackText: fallbackText, font: font))
            emoticonString.addAttributes(attributes, range: NSRange(location: 0, length: emoticonString.length))
            attributedString.replaceCharacters(in: range, with: emoticonString)
        }
    }
    
    private func removeParsingArtefacts(_ attributedString: NSMutableAttributedString) {
        guard attributedString.length > 0 else {
            return
        }
        
        // Ruma's markdown parsing sometimes inserts extra trailing new lines
        // https://github.com/ruma/ruma/blob/c3dc6de3e03b2ca131eab889a9d310ef160b95ac/crates/ruma-events/src/room/message.rs#L962
        while (attributedString.string as NSString).hasSuffixCharacter(from: .whitespacesAndNewlines) {
            attributedString.deleteCharacters(in: .init(location: attributedString.length - 1, length: 1))
        }
    }
}

private nonisolated struct TextParsingMatch {
    enum MatchType {
        case userID(identifier: String)
        case roomAlias(alias: String)
        case matrixURI(uri: String)
        case link(urlString: String)
        case atRoom
    }
    
    let type: MatchType
    let range: NSRange
    
    var link: URL? {
        switch type {
        case .userID(let identifier):
            return try? URL(string: matrixToUserPermalink(userId: identifier))
        case .link(let urlString):
            return URL(string: urlString)
        default:
            return nil
        }
    }
}

private nonisolated extension NSMutableAttributedString {
    func setFontPreservingSymbolicTraits(_ newFont: UIFont) {
        enumerateAttribute(.font, in: NSRange(location: 0, length: length)) { value, range, _ in
            if let oldFont = value as? UIFont {
                // keep the traits (bold, italic, etc.)
                let traits = oldFont.fontDescriptor.symbolicTraits
                if let descriptor = newFont.fontDescriptor.withSymbolicTraits(traits) {
                    let updatedFont = UIFont(descriptor: descriptor, size: newFont.pointSize)
                    addAttribute(.font, value: updatedFont, range: range)
                } else {
                    // fallback if traits can't be applied
                    addAttribute(.font, value: newFont, range: range)
                }
            } else {
                addAttribute(.font, value: newFont, range: range)
            }
        }
    }
}

private nonisolated extension NSString {
    func hasSuffixCharacter(from characterSet: CharacterSet) -> Bool {
        if length == 0 {
            return false
        }
        
        let lastChar = character(at: length - 1)
        
        return (characterSet as NSCharacterSet).characterIsMember(lastChar)
    }
}
