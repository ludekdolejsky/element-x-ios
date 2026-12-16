//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

struct NitroGIFPickerPresentation: View {
    @State private var viewModel: NitroGIFPickerScreenViewModel
    @State private var soundViewModel: NitroSoundPickerViewModel
    @State private var showsSounds = false
    let onAction: (NitroGIFPickerScreenViewModelAction) -> Void
    
    init(configuration: NitroGIFConfiguration,
         userID: String,
         sendSound: @escaping (URL, NitroSoundClip) async -> Bool = { _, _ in false },
         onAction: @escaping (NitroGIFPickerScreenViewModelAction) -> Void) {
        _viewModel = State(initialValue: NitroGIFPickerScreenViewModel(userID: userID,
                                                                       service: NitroGIFService(configuration: configuration)))
        self.onAction = onAction
        _soundViewModel = State(initialValue: NitroSoundPickerViewModel(send: sendSound) { onAction(.dismiss) })
    }
    
    var body: some View {
        VStack(spacing: 0) {
            Picker(UntranslatedL10n.actionNitroMediaIos, selection: $showsSounds) {
                Text(UntranslatedL10n.actionNitroGifIos).tag(false)
                Text(UntranslatedL10n.screenNitroSoundsTitleIos).tag(true)
            }
            .pickerStyle(.segmented)
            .disabled(soundViewModel.context.viewState.busy || viewModel.context.viewState.isDownloading)
            .padding()
            ZStack {
                NitroGIFPickerScreen(context: viewModel.context)
                    .opacity(showsSounds ? 0 : 1)
                    .allowsHitTesting(!showsSounds)
                    .accessibilityHidden(showsSounds)
                NitroSoundPicker(context: soundViewModel.context) { onAction(.dismiss) }
                    .opacity(showsSounds ? 1 : 0)
                    .allowsHitTesting(showsSounds)
                    .accessibilityHidden(!showsSounds)
            }
        }
        .onReceive(viewModel.actionsPublisher, perform: onAction)
        .onChange(of: showsSounds) { _, _ in
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            soundViewModel.context.send(viewAction: .stop)
            if showsSounds {
                viewModel.context.send(viewAction: .stop)
                soundViewModel.context.send(viewAction: .load)
            } else if viewModel.context.viewState.results.isEmpty {
                viewModel.context.send(viewAction: .search)
            }
        }
        .onDisappear { soundViewModel.context.send(viewAction: .stop) }
        .interactiveDismissDisabled(viewModel.context.viewState.isDownloading)
    }
}
