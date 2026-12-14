//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

enum NitroRoomWidgetPanelLayout: Equatable, Codable {
    case strip
    case half
    case full
    case flexible(fraction: Double)
    
    var revealingDrawing: Self {
        self == .strip ? .half : self
    }
}

enum NitroRoomWidgetPanelPosition: String, Codable, CaseIterable {
    case top
    case bottom
}

struct NitroRoomWidgetPanelPlacement: Equatable, Codable {
    var position = NitroRoomWidgetPanelPosition.top
    var coversComposer = false
}

struct NitroRoomWidgetSession: Equatable {
    let widgetID: String?
    let layout: NitroRoomWidgetPanelLayout
}

protocol NitroRoomWidgetSessionStoreProtocol: AnyObject {
    func session(for roomID: String) -> NitroRoomWidgetSession?
    func preferredLayout(for roomID: String) -> NitroRoomWidgetPanelLayout?
    func flexibleFraction(for roomID: String) -> Double
    func preferredPlacement(for roomID: String) -> NitroRoomWidgetPanelPlacement
    func primaryWidgetID(in widgets: [NitroRoomWidget]) -> String?
    func setSession(_ session: NitroRoomWidgetSession, for roomID: String)
    func setPreferredLayout(_ layout: NitroRoomWidgetPanelLayout, for roomID: String)
    func setPreferredPlacement(_ placement: NitroRoomWidgetPanelPlacement, for roomID: String)
    func removeSession(for roomID: String)
}

final class NitroRoomWidgetSessionStore: NitroRoomWidgetSessionStoreProtocol {
    private var sessions = [String: NitroRoomWidgetSession]()
    private var preferredLayouts = [String: NitroRoomWidgetPanelLayout]()
    private let defaults: UserDefaults?
    
    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
    }
    
    func session(for roomID: String) -> NitroRoomWidgetSession? {
        sessions[roomID]
    }
    
    func preferredLayout(for roomID: String) -> NitroRoomWidgetPanelLayout? {
        if let layout = preferredLayouts[roomID] {
            return layout
        }
        guard let data = defaults?.data(forKey: "nitro.widget.layout.\(roomID)"),
              let layout = try? JSONDecoder().decode(NitroRoomWidgetPanelLayout.self, from: data) else { return nil }
        return layout
    }
    
    func flexibleFraction(for roomID: String) -> Double {
        let fraction = defaults?.double(forKey: "nitro.widget.fraction.\(roomID)") ?? 0
        return fraction.isFinite && fraction > 0 && fraction <= 1 ? fraction : 0.5
    }
    
    func preferredPlacement(for roomID: String) -> NitroRoomWidgetPanelPlacement {
        guard let data = defaults?.data(forKey: "nitro.widget.placement.\(roomID)"),
              let placement = try? JSONDecoder().decode(NitroRoomWidgetPanelPlacement.self, from: data) else { return .init() }
        return placement
    }
    
    func setPreferredPlacement(_ placement: NitroRoomWidgetPanelPlacement, for roomID: String) {
        if let data = try? JSONEncoder().encode(placement) {
            defaults?.set(data, forKey: "nitro.widget.placement.\(roomID)")
        }
    }
    
    func primaryWidgetID(in widgets: [NitroRoomWidget]) -> String? {
        widgets.count == 1 ? widgets[0].id : nil
    }
    
    func setSession(_ session: NitroRoomWidgetSession, for roomID: String) {
        sessions[roomID] = session
        setPreferredLayout(session.layout, for: roomID)
    }
    
    func setPreferredLayout(_ layout: NitroRoomWidgetPanelLayout, for roomID: String) {
        preferredLayouts[roomID] = layout
        if let data = try? JSONEncoder().encode(layout) {
            defaults?.set(data, forKey: "nitro.widget.layout.\(roomID)")
        }
        if case .flexible(let fraction) = layout, fraction.isFinite, fraction > 0, fraction <= 1 {
            defaults?.set(fraction, forKey: "nitro.widget.fraction.\(roomID)")
        }
    }
    
    func removeSession(for roomID: String) {
        sessions[roomID] = nil
    }
}
