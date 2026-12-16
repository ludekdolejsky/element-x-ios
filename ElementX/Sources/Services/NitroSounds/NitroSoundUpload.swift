// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

import MatrixRustSDK
import SwiftUI

final class NitroSoundUpload {
    private var handle: SendAttachmentJoinHandleProtocol?
    private var cancelled = false
    
    func send(url: URL, clip: NitroSoundClip, replyEventID: String?, timeline: TimelineControllerProtocol) async -> Bool {
        await withTaskCancellationHandler {
            guard !Task.isCancelled else { return false }
            let result = await timeline.sendVoiceMessage(url: url,
                                                         audioInfo: .init(duration: Double(clip.duration) / 1000, size: UInt64(clip.size), mimetype: "audio/ogg"),
                                                         waveform: clip.waveform.map { Float($0) / 1024 },
                                                         inReplyToEventID: replyEventID) { [self] handle in
                self.handle = handle
                if cancelled {
                    handle.cancel()
                }
            }
            handle = nil
            if case .success = result {
                return !Task.isCancelled
            }
            return false
        } onCancel: {
            Task { @MainActor in
                self.cancelled = true
                self.handle?.cancel()
            }
        }
    }
}
