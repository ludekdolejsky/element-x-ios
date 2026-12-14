//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import CoreGraphics
import Foundation

typealias NitroRoomWidgetJavaScriptEvaluator = (String) async throws -> Void
typealias NitroRoomWidgetDocumentID = UUID

enum NitroRoomWidgetsScreenViewModelAction: CustomStringConvertible {
    case dismiss
    case navigate(URL)
    case attachment(NitroRoomWidgetAttachmentPreview)
    
    var description: String {
        switch self {
        case .dismiss: "dismiss"
        case .navigate: "navigate"
        case .attachment: "attachment"
        }
    }
}

enum NitroRoomWidgetsScreenViewAction {
    case appeared
    case disappeared
    case dismiss
    case select(NitroRoomWidget)
    case retry
    case webViewStarted(NitroRoomWidgetDocumentID)
    case webViewReady(NitroRoomWidgetDocumentID, NitroRoomWidgetJavaScriptEvaluator)
    case webViewStopped(NitroRoomWidgetDocumentID)
    case webViewFailed(NitroRoomWidgetDocumentID?)
    case widgetReadinessTimedOut(NitroRoomWidgetDocumentID)
    case widgetMessage(String, documentID: NitroRoomWidgetDocumentID, javaScriptEvaluator: NitroRoomWidgetJavaScriptEvaluator)
}

enum NitroRoomWidgetsScreenDestination: Equatable, Sendable {
    case list
    case loading(NitroRoomWidget)
    case widget(NitroRoomWidget, URL)
    case error(NitroRoomWidget)
}

struct NitroRoomWidgetsScreenViewState: BindableState {
    let widgets: [NitroRoomWidget]
    var destination: NitroRoomWidgetsScreenDestination
    var bindings = NitroRoomWidgetsScreenViewStateBindings()
}

struct NitroRoomWidgetsScreenViewStateBindings {
    var javaScriptEvaluator: NitroRoomWidgetJavaScriptEvaluator?
}

final class NitroRoomWidgetPanelController: ObservableObject {
    @Published private(set) var context: NitroRoomWidgetsScreenViewModel.Context?
    @Published private(set) var layout = NitroRoomWidgetPanelLayout.full
    @Published private(set) var placement = NitroRoomWidgetPanelPlacement()
    private var lastFlexibleFraction = 0.5
    private var onLayoutChange: ((NitroRoomWidgetPanelLayout) -> Void)?
    private var onPlacementChange: ((NitroRoomWidgetPanelPlacement) -> Void)?
    
    var isPresented: Bool {
        context != nil
    }
    
    var canCoverComposer: Bool {
        guard placement.position == .bottom else { return false }
        switch layout {
        case .full, .flexible: return true
        case .strip, .half: return false
        }
    }
    
    var coversComposer: Bool {
        isPresented && canCoverComposer && placement.coversComposer
    }
    
    func present(context: NitroRoomWidgetsScreenViewModel.Context,
                 layout: NitroRoomWidgetPanelLayout = .full,
                 flexibleFraction: Double = 0.5,
                 placement: NitroRoomWidgetPanelPlacement = .init(),
                 onPlacementChange: ((NitroRoomWidgetPanelPlacement) -> Void)? = nil,
                 onLayoutChange: ((NitroRoomWidgetPanelLayout) -> Void)? = nil) {
        self.context = context
        self.placement = placement
        self.onPlacementChange = onPlacementChange
        lastFlexibleFraction = flexibleFraction.isFinite ? min(max(flexibleFraction, 0), 1) : 0.5
        self.onLayoutChange = onLayoutChange
        setLayout(layout)
    }
    
    func dismiss() {
        context = nil
        layout = .full
        onLayoutChange = nil
        onPlacementChange = nil
        placement = .init()
    }
    
    func expand() {
        setLayout(.full)
    }
    
    func collapse() {
        setLayout(.half)
    }
    
    func setLayout(_ layout: NitroRoomWidgetPanelLayout) {
        if case .flexible(let fraction) = layout {
            lastFlexibleFraction = fraction.isFinite ? min(max(fraction, 0), 1) : 0.5
            self.layout = .flexible(fraction: lastFlexibleFraction)
        } else {
            self.layout = layout
        }
        commitLayout()
    }
    
    func restoreFlexible() {
        setLayout(.flexible(fraction: lastFlexibleFraction))
    }
    
    func setPosition(_ position: NitroRoomWidgetPanelPosition) {
        placement.position = position
        onPlacementChange?(placement)
    }
    
    func setCoversComposer(_ coversComposer: Bool) {
        placement.coversComposer = coversComposer
        onPlacementChange?(placement)
    }
    
    func resize(from startHeight: CGFloat, translation: CGFloat, availableHeight: CGFloat) {
        let direction: CGFloat = placement.position == .top ? 1 : -1
        resize(to: startHeight + direction * translation, availableHeight: availableHeight)
    }
    
    func resize(to height: CGFloat, availableHeight: CGFloat) {
        guard availableHeight.isFinite, availableHeight > 0, height.isFinite else { return }
        let boundedHeight = min(max(height, min(160, availableHeight)), availableHeight)
        lastFlexibleFraction = Double(boundedHeight / availableHeight)
        layout = .flexible(fraction: lastFlexibleFraction)
    }
    
    func commitLayout() {
        onLayoutChange?(layout)
    }
    
    func height(availableHeight: CGFloat) -> CGFloat {
        height(for: layout, availableHeight: availableHeight)
    }
    
    private func height(for layout: NitroRoomWidgetPanelLayout, availableHeight: CGFloat) -> CGFloat {
        let usableHeight = availableHeight.isFinite ? max(availableHeight, 0) : 0
        
        switch layout {
        case .strip:
            return min(44, usableHeight)
        case .half:
            return max(usableHeight * 0.5, min(44, usableHeight))
        case .full:
            return usableHeight
        case .flexible(let fraction):
            return min(usableHeight, max(160, usableHeight * fraction))
        }
    }
}

extension NitroRoomWidgetsScreenDestination {
    var widgetID: String? {
        switch self {
        case .list:
            nil
        case .loading(let widget), .widget(let widget, _), .error(let widget):
            widget.id
        }
    }
}
