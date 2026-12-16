// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

final class NitroThreadReadService {
    private let room: JoinedRoomProxyProtocol
    private let userSettings: UserSettings
    
    init(room: JoinedRoomProxyProtocol, userSettings: UserSettings) {
        self.room = room
        self.userSettings = userSettings
    }
    
    func markRead(_ items: [RoomThreadListItem]) async -> Bool {
        var success = true
        for item in items {
            guard !Task.isCancelled else { return false }
            guard let eventID = item.latestMessageDetails?.eventID, eventID != item.id else { continue }
            guard case .success(let timeline) = await room.threadTimeline(eventID: item.id) else {
                success = false
                continue
            }
            guard !Task.isCancelled else { return false }
            if case .failure = await timeline.sendReadReceipt(for: eventID, type: userSettings.account.sharePresence ? .read : .readPrivate) {
                success = false
            }
        }
        return success
    }
}
