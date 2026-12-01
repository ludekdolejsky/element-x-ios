//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import MatrixRustSDK
import MatrixRustSDKMocks
import Testing

struct NitroRoomWidgetDriverTests {
    @Test("Room widgets cannot acquire messaging, media, or RTC capabilities")
    func deniedCapabilities() {
        let driver = NitroRoomWidgetDriver(room: RoomSDKMock(.init()))
        let requested = WidgetCapabilities(read: [],
                                           send: [],
                                           requiresClient: true,
                                           updateDelayedEvent: true,
                                           sendDelayedEvent: true,
                                           downloadFiles: true,
                                           rtcTransports: true,
                                           rtcLivekitGetToken: true,
                                           rtcLivekitDelegateDelayedLeave: true,
                                           sendStickyEvent: true,
                                           receiveStickyEvent: true)
        
        let granted = driver.acquireCapabilities(capabilities: requested)
        
        #expect(granted.read.isEmpty)
        #expect(granted.send.isEmpty)
        #expect(!granted.requiresClient)
        #expect(!granted.updateDelayedEvent)
        #expect(!granted.sendDelayedEvent)
        #expect(!granted.downloadFiles)
        #expect(!granted.rtcTransports)
        #expect(!granted.rtcLivekitGetToken)
        #expect(!granted.rtcLivekitDelegateDelayedLeave)
        #expect(!granted.sendStickyEvent)
        #expect(!granted.receiveStickyEvent)
    }
}
