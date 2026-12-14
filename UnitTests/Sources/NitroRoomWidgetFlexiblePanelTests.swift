//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing

final class NitroRoomWidgetFlexiblePanelTests {
    private let suiteName: String
    private let defaults: UserDefaults
    
    init() throws {
        suiteName = "NitroWidgetFlexibleTests.\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: suiteName))
        defaults.removePersistentDomain(forName: suiteName)
    }
    
    isolated deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }
    
    @Test("Dragging changes height without replacing the widget context")
    func dragging() {
        let context = StateStoreViewModelV2<NitroRoomWidgetsScreenViewState, NitroRoomWidgetsScreenViewAction>(initialViewState: .init(widgets: [], destination: .list)).context
        let controller = NitroRoomWidgetPanelController()
        var saved: NitroRoomWidgetPanelLayout?
        controller.present(context: context, onLayoutChange: { saved = $0 })
        #expect(controller.layout == .full)
        controller.resize(to: 240, availableHeight: 800)
        #expect(controller.layout == .flexible(fraction: 0.3))
        #expect(controller.context === context)
        #expect(saved == .full)
        controller.commitLayout()
        #expect(saved == .flexible(fraction: 0.3))
    }
    
    @Test("Flexible sizing clamps to usable space and adapts without losing its fraction")
    func limitsAndRotation() {
        let controller = NitroRoomWidgetPanelController()
        #expect(controller.layout == .full)
        controller.resize(to: 10, availableHeight: 800)
        #expect(controller.height(availableHeight: 800) == 160)
        #expect(controller.height(availableHeight: 400) == 160)
        #expect(controller.height(availableHeight: 100) == 100)
        #expect(controller.layout == .flexible(fraction: 0.2))
        #expect(controller.height(availableHeight: 800) == 160)
        controller.resize(to: 2000, availableHeight: 800)
        #expect(controller.height(availableHeight: 800) == 800)
        controller.resize(to: .nan, availableHeight: 800)
        controller.resize(to: 300, availableHeight: 0)
        #expect(controller.height(availableHeight: 800) == 800)
        #expect(controller.height(availableHeight: -1) == 0)
    }
    
    @Test("Full screen returns to the last flexible height")
    func fullScreenReturn() {
        let controller = NitroRoomWidgetPanelController()
        #expect(controller.layout == .full)
        controller.resize(to: 300, availableHeight: 1000)
        controller.expand()
        #expect(controller.layout == .full)
        controller.restoreFlexible()
        #expect(controller.layout == .flexible(fraction: 0.3))
    }
    
    @Test("A recreated controller restores the saved flexible height even from full screen")
    func restoredController() {
        let context = StateStoreViewModelV2<NitroRoomWidgetsScreenViewState, NitroRoomWidgetsScreenViewAction>(initialViewState: .init(widgets: [], destination: .list)).context
        let controller = NitroRoomWidgetPanelController()
        #expect(!controller.isPresented)
        controller.present(context: context, layout: .full, flexibleFraction: 0.25)
        controller.restoreFlexible()
        #expect(controller.height(availableHeight: 1000) == 250)
        #expect(controller.context === context)
    }
    
    @Test("Room layout and flexible height survive store recreation without opening a panel")
    func persistentRoomPreferences() {
        let store = NitroRoomWidgetSessionStore(defaults: defaults)
        #expect(store.preferredLayout(for: "!first:test") == nil)
        store.setPreferredLayout(.flexible(fraction: 0.25), for: "!first:test")
        store.setPreferredLayout(.full, for: "!first:test")
        store.setPreferredLayout(.half, for: "!second:test")
        let restored = NitroRoomWidgetSessionStore(defaults: defaults)
        #expect(restored.preferredLayout(for: "!first:test") == .full)
        #expect(restored.flexibleFraction(for: "!first:test") == 0.25)
        #expect(restored.preferredLayout(for: "!second:test") == .half)
        #expect(restored.flexibleFraction(for: "!second:test") == 0.5)
        #expect(restored.session(for: "!first:test") == nil)
        #expect(restored.preferredLayout(for: "!unknown:test") == nil)
    }
    
    @Test("Closing a panel preserves its preference for the next launch")
    func closingPanel() {
        let store = NitroRoomWidgetSessionStore(defaults: defaults)
        #expect(store.session(for: "!room:test") == nil)
        store.setSession(.init(widgetID: "screenshots", layout: .flexible(fraction: 0.4)), for: "!room:test")
        store.removeSession(for: "!room:test")
        let restored = NitroRoomWidgetSessionStore(defaults: defaults)
        #expect(restored.session(for: "!room:test") == nil)
        #expect(restored.preferredLayout(for: "!room:test") == .flexible(fraction: 0.4))
    }
    
    @Test("Corrupt saved preferences fall back safely")
    func corruptPreferences() {
        let store = NitroRoomWidgetSessionStore(defaults: defaults)
        #expect(store.preferredLayout(for: "!room:test") == nil)
        defaults.set(Data("not json".utf8), forKey: "nitro.widget.layout.!room:test")
        defaults.set(Double.nan, forKey: "nitro.widget.fraction.!room:test")
        #expect(store.preferredLayout(for: "!room:test") == nil)
        #expect(store.flexibleFraction(for: "!room:test") == 0.5)
    }
    
    @Test("Only bottom full and flexible panels cover the composer",
          arguments: [NitroRoomWidgetPanelPosition.top, .bottom],
          [NitroRoomWidgetPanelLayout.strip, .half, .full, .flexible(fraction: 0.3)])
    func composerCoverage(position: NitroRoomWidgetPanelPosition, layout: NitroRoomWidgetPanelLayout) {
        let context = StateStoreViewModelV2<NitroRoomWidgetsScreenViewState, NitroRoomWidgetsScreenViewAction>(initialViewState: .init(widgets: [], destination: .list)).context
        let controller = NitroRoomWidgetPanelController()
        #expect(!controller.coversComposer)
        controller.present(context: context, layout: layout, placement: .init(position: position, coversComposer: true))
        #expect(controller.coversComposer == (position == .bottom && layout != .strip && layout != .half))
        controller.setCoversComposer(false)
        #expect(!controller.coversComposer)
        controller.setCoversComposer(true)
        controller.dismiss()
        #expect(!controller.coversComposer)
    }
    
    @Test("Changing placement preserves the context and reports both preferences")
    func placementChanges() {
        let context = StateStoreViewModelV2<NitroRoomWidgetsScreenViewState, NitroRoomWidgetsScreenViewAction>(initialViewState: .init(widgets: [], destination: .list)).context
        let controller = NitroRoomWidgetPanelController()
        var saved: NitroRoomWidgetPanelPlacement?
        controller.present(context: context, onPlacementChange: { saved = $0 })
        #expect(controller.placement == .init())
        #expect(saved == nil)
        controller.setPosition(.bottom)
        #expect(saved == .init(position: .bottom))
        controller.setCoversComposer(true)
        #expect(saved == .init(position: .bottom, coversComposer: true))
        #expect(controller.coversComposer)
        controller.collapse()
        #expect(!controller.coversComposer)
        #expect(controller.placement.coversComposer)
        controller.expand()
        #expect(controller.coversComposer)
        controller.setPosition(.top)
        #expect(!controller.coversComposer)
        #expect(controller.context === context)
    }
    
    @Test("Bottom panels grow upward and top panels grow downward",
          arguments: [NitroRoomWidgetPanelPosition.top, .bottom])
    func directionalResize(position: NitroRoomWidgetPanelPosition) {
        let controller = NitroRoomWidgetPanelController()
        #expect(controller.layout == .full)
        controller.setPosition(position)
        controller.resize(from: 300, translation: -100, availableHeight: 1000)
        #expect(controller.height(availableHeight: 1000) == (position == .bottom ? 400 : 200))
    }
    
    @Test("Placement survives store recreation independently for each room")
    func persistentPlacement() {
        let store = NitroRoomWidgetSessionStore(defaults: defaults)
        #expect(store.preferredPlacement(for: "!first:test") == .init())
        store.setPreferredPlacement(.init(position: .bottom, coversComposer: true), for: "!first:test")
        store.setPreferredPlacement(.init(position: .bottom), for: "!second:test")
        store.setPreferredLayout(.flexible(fraction: 0.25), for: "!first:test")
        store.removeSession(for: "!first:test")
        let restored = NitroRoomWidgetSessionStore(defaults: defaults)
        #expect(restored.preferredPlacement(for: "!first:test") == .init(position: .bottom, coversComposer: true))
        #expect(restored.preferredPlacement(for: "!second:test") == .init(position: .bottom))
        #expect(restored.preferredPlacement(for: "!unknown:test") == .init())
        #expect(restored.preferredLayout(for: "!first:test") == .flexible(fraction: 0.25))
        defaults.set(Data("invalid".utf8), forKey: "nitro.widget.placement.!first:test")
        #expect(restored.preferredPlacement(for: "!first:test") == .init())
    }
}
