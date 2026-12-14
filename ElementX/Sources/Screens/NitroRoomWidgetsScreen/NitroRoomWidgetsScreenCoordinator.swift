//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import SwiftUI

struct NitroRoomWidgetsScreenCoordinatorParameters {
    let widgets: [NitroRoomWidget]
    let initialWidgetID: String?
    let colorScheme: ColorScheme
    let driverFactory: () -> NitroRoomWidgetDriverProtocol?
    var draftStore: NitroSketchDraftStore?
    var roomID: String?
    var sketchImport: NitroSketchImport?
}

enum NitroRoomWidgetsScreenCoordinatorAction: CustomStringConvertible {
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

final class NitroRoomWidgetsScreenCoordinator: CoordinatorProtocol {
    private let viewModel: NitroRoomWidgetsScreenViewModelProtocol
    private let actionsSubject = PassthroughSubject<NitroRoomWidgetsScreenCoordinatorAction, Never>()
    private var cancellables = Set<AnyCancellable>()
    
    var actionsPublisher: AnyPublisher<NitroRoomWidgetsScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    var context: NitroRoomWidgetsScreenViewModel.Context {
        viewModel.context
    }
    
    init(parameters: NitroRoomWidgetsScreenCoordinatorParameters) {
        viewModel = NitroRoomWidgetsScreenViewModel(widgets: parameters.widgets,
                                                    initialWidgetID: parameters.initialWidgetID,
                                                    colorScheme: parameters.colorScheme,
                                                    driverFactory: parameters.driverFactory,
                                                    draftStore: parameters.draftStore, roomID: parameters.roomID,
                                                    sketchImport: parameters.sketchImport)
    }
    
    func start() {
        viewModel.actions
            .sink { [weak self] action in
                switch action {
                case .dismiss:
                    self?.actionsSubject.send(.dismiss)
                case .navigate(let url):
                    self?.actionsSubject.send(.navigate(url))
                case .attachment(let attachment):
                    self?.actionsSubject.send(.attachment(attachment))
                }
            }
            .store(in: &cancellables)
    }
    
    func stop() {
        viewModel.stop()
    }
    
    func offerSketchImport(_ attachment: NitroSketchImport) -> Bool {
        viewModel.offerSketchImport(attachment)
    }
    
    func toPresentable() -> AnyView {
        AnyView(NitroRoomWidgetsScreen(context: viewModel.context))
    }
}
