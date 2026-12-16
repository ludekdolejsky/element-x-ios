// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

protocol NitroRichMediaSender: Sendable {
    func sendRichMedia(_ media: [MediaInfo], caption: String, html: String, galleryEnabled: Bool) async -> Result<Int, TimelineProxyError>
}

enum NitroMediaCaptionError: Error {
    case unsupportedSender
}

extension TimelineController: NitroRichMediaSender { }
extension TimelineProxy: NitroRichMediaSender { }
