// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

@testable import ElementX
import SwiftUI
import Testing

struct NitroThreadReadServiceTests {
    @Test("Mark read sends a receipt for the snapshot reply, not the root")
    func snapshotReceipt() async {
        let room = JoinedRoomProxyMock(.init())
        let timeline = TimelineProxyMock(.init())
        room.threadTimelineEventIDReturnValue = .success(timeline)
        let settings = UserSettings.mock()
        settings.account.sharePresence = false
        let service = NitroThreadReadService(room: room, userSettings: settings)
        #expect(timeline.sendReadReceiptForTypeCallsCount == 0)
        let success = await service.markRead([item(latestID: "$reply")])
        #expect(success)
        #expect(room.threadTimelineEventIDReceivedEventID == "$root")
        #expect(timeline.sendReadReceiptForTypeReceivedArguments?.eventID == "$reply")
        #expect(timeline.sendReadReceiptForTypeReceivedArguments?.type == .readPrivate)
    }
    
    @Test("A root without replies is not acknowledged as a thread reply")
    func rootOnly() async {
        let room = JoinedRoomProxyMock(.init())
        let service = NitroThreadReadService(room: room, userSettings: .mock())
        let success = await service.markRead([item(latestID: "$root")])
        #expect(success)
        #expect(room.threadTimelineEventIDCallsCount == 0)
    }
    
    @Test("Cancellation prevents additional thread requests")
    func cancellation() async {
        let room = JoinedRoomProxyMock(.init())
        let service = NitroThreadReadService(room: room, userSettings: .mock())
        let snapshot = [item(latestID: "$reply")]
        let task = Task { await service.markRead(snapshot) }
        task.cancel()
        let success = await task.value
        #expect(!success)
        #expect(room.threadTimelineEventIDCallsCount == 0)
    }
    
    private func item(latestID: String) -> RoomThreadListItem {
        .init(id: "$root", rootMessageDetails: .init(sender: .test, timestamp: .distantPast, message: nil),
              latestMessageDetails: .init(eventID: latestID, sender: .test, timestamp: .now, message: nil), numberOfReplies: 1)
    }
}
