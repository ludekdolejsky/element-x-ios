//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
@testable import ElementX
import Foundation
import SwiftUI
import Testing

struct NitroSketchImportTests {
    @Test("Standalone scenes can exceed two megabytes but not the ten megabyte scene budget")
    func largeScene() throws {
        let scene = #"{"type":"excalidraw","elements":[],"padding":""# + String(repeating: "a", count: 3 * 1024 * 1024) + #""}"#
        let drawing = try NitroSketchImport(data: Data(scene.utf8))
        let first = try response(drawing, payload: ["operation": "read", "offset": 0])
        #expect(first["bytes"] as? Int == scene.utf8.count)
        #expect(throws: (any Error).self) { try NitroSketchImport(data: Data(repeating: 0, count: NitroSketchLimits.sceneBytes + 1)) }
    }
    
    @Test("Offering a drawing preserves the live widget document and driver")
    func reuse() async throws {
        let url = try #require(URL(string: "https://pub-artifacts.nitrovery.com/sketchbook"))
        let widget = NitroRoomWidget(id: "com.nitrovery.sketchbook", name: "Sketchbook", type: "com.nitrovery.sketchbook",
                                     url: url, waitForIframeLoad: true)
        let driver = SketchImportDriver()
        let coordinator = NitroRoomWidgetsScreenCoordinator(parameters: .init(widgets: [widget], initialWidgetID: widget.id,
                                                                              colorScheme: .light) { driver })
        defer { coordinator.stop() }
        coordinator.start()
        let context = coordinator.context
        let loaded = deferFulfillment(context.observe(\.viewState.destination)) { $0 == .widget(widget, url) }
        context.send(viewAction: .appeared)
        try await loaded.fulfill()
        let documentID = NitroRoomWidgetDocumentID()
        context.send(viewAction: .webViewStarted(documentID))
        let stops = driver.stops
        let drawing = try NitroSketchImport(data: Data(#"{"type":"excalidraw","elements":[]}"#.utf8))
        await waitForConfirmation(timeout: .seconds(2)) { notified in
            context.send(viewAction: .webViewReady(documentID) { script in
                if script.contains("nitro-sketch-import-available") {
                    notified()
                }
            })
            #expect(coordinator.offerSketchImport(drawing))
        }
        #expect(coordinator.context === context)
        #expect(driver.starts == 1)
        #expect(driver.stops == stops)
        #expect(context.viewState.destination == .widget(widget, url))
    }
    
    @Test("Explicit drawing opens reveal collapsed panels without shrinking visible panels")
    func layout() {
        #expect(NitroRoomWidgetPanelLayout.strip.revealingDrawing == .half)
        #expect(NitroRoomWidgetPanelLayout.half.revealingDrawing == .half)
        #expect(NitroRoomWidgetPanelLayout.full.revealingDrawing == .full)
    }
    
    @Test("The timeline offers Sketchbook for PNG candidates, not ordinary JPEGs", arguments: ["drawing.png", "photo.jpg"])
    func menu(filename: String) throws {
        let item = ImageRoomTimelineItem(id: .randomEvent, timestamp: .mock, isOutgoing: false,
                                         isEditable: false, canBeRepliedTo: true, sender: .init(id: "@alice:test"),
                                         content: .init(filename: filename, source: .mockImage, imageInfo: .mockImage(withThumbnail: false)))
        let actions = try #require(TimelineItemMenuActionProvider(timelineItem: item,
                                                                  canCurrentUserSendMessage: false,
                                                                  canCurrentUserRedactSelf: false,
                                                                  canCurrentUserRedactOthers: false,
                                                                  canCurrentUserPin: false,
                                                                  pinnedEventIDs: [], isViewSourceEnabled: false,
                                                                  areThreadsEnabled: true, timelineKind: .live,
                                                                  emojiProvider: EmojiProvider(userSettings: .mock())).makeActions())
        #expect(actions.actions.contains(.openSketchbook) == filename.hasSuffix(".png"))
    }
    
    @Test("The attachment is read in bounded chunks and disappears after acknowledgement")
    func transfer() throws {
        let data = Data((#"{"type":"excalidraw","elements":[],"padding":""# + String(repeating: "a", count: 70000) + #""}"#).utf8)
        let drawing = try NitroSketchImport(data: data)
        let first = try response(drawing, payload: ["operation": "read", "offset": 0])
        let identifier = try #require(first["id"] as? String)
        #expect(first["filename"] as? String == "drawing.excalidraw")
        let firstBase64 = try #require(first["base64"] as? String)
        let firstBytes = try #require(Data(base64Encoded: firstBase64))
        #expect(firstBytes.count == 65536)
        let second = try response(drawing, payload: ["operation": "read", "offset": firstBytes.count, "id": identifier])
        let secondBase64 = try #require(second["base64"] as? String)
        let secondBytes = try #require(Data(base64Encoded: secondBase64))
        #expect(firstBytes + secondBytes == data)
        _ = try response(drawing, payload: ["operation": "ack", "id": "stale-import"])
        #expect(try response(drawing, payload: ["operation": "read", "offset": 0])["status"] as? String == "ready")
        _ = try response(drawing, payload: ["operation": "ack", "id": identifier])
        #expect(try response(drawing, payload: ["operation": "read", "offset": 0])["status"] as? String == "empty")
    }
    
    @Test("Invalid offsets and an absent attachment never expose bytes")
    func empty() throws {
        let drawing = try NitroSketchImport(data: Data(#"{"type":"excalidraw","elements":[]}"#.utf8))
        for offset in [-1, Int.max] {
            #expect(try response(drawing, payload: ["operation": "read", "offset": offset])["base64"] == nil)
        }
        #expect(try response(NitroSketchImport(), payload: ["operation": "read", "offset": 0])["status"] as? String == "empty")
    }
    
    @Test("Only requests from the dedicated widget with the import action are answered")
    func scope() throws {
        let drawing = NitroSketchImport()
        let request = try message(["operation": "read", "offset": 0])
        #expect(drawing.reply(to: request.replacingOccurrences(of: "com.nitrovery.sketchbook", with: "other")) == nil)
        #expect(drawing.reply(to: request.replacingOccurrences(of: "fromWidget", with: "toWidget")) == nil)
        #expect(drawing.reply(to: request.replacingOccurrences(of: NitroSketchImport.action, with: "other")) == nil)
    }
    
    @Test("Empty, oversized and unrelated files are rejected")
    func invalid() {
        for data in [Data(), Data(repeating: 0, count: 4_194_305), Data("{}".utf8), Data("not a drawing".utf8)] {
            #expect(throws: (any Error).self) { try NitroSketchImport(data: data) }
        }
    }
    
    private func response(_ drawing: NitroSketchImport, payload: [String: Any]) throws -> [String: Any] {
        let reply = try #require(drawing.reply(to: message(payload)))
        let envelope = try #require(JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
        return try #require(envelope["response"] as? [String: Any])
    }
    
    private func message(_ payload: [String: Any]) throws -> String {
        let envelope: [String: Any] = ["api": "fromWidget", "widgetId": "com.nitrovery.sketchbook",
                                       "requestId": "import-test", "action": NitroSketchImport.action, "data": payload]
        return try #require(String(data: JSONSerialization.data(withJSONObject: envelope), encoding: .utf8))
    }
}

private final class SketchImportDriver: NitroRoomWidgetDriverProtocol {
    private let subject = PassthroughSubject<String, Never>()
    var starts = 0
    var stops = 0
    var messagePublisher: AnyPublisher<String, Never> {
        subject.eraseToAnyPublisher()
    }
    
    func start(widget: NitroRoomWidget, colorScheme: ColorScheme) async -> Result<URL, NitroRoomWidgetDriverError> {
        starts += 1
        return .success(widget.url)
    }
    
    func send(_ message: String) async { }
    func restart() -> Result<Void, NitroRoomWidgetDriverError> {
        .success(())
    }
    
    func stop() {
        stops += 1
    }
}
