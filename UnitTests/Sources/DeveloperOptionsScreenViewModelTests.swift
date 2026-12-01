//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Testing

struct DeveloperOptionsScreenViewModelTests {
    @Test("Timeline diagnostic actions increment their corresponding reload counters")
    func timelineDiagnostics() {
        let appSettings = AppSettings.volatile()
        let viewModel = DeveloperOptionsScreenViewModel(developerOptions: appSettings,
                                                        screenHook: AppHooks().developerOptionsScreenHook,
                                                        clientProxy: nil)
        
        #expect(appSettings.timelineCellReloadRequestID == 0)
        #expect(appSettings.timelineViewRebuildRequestID == 0)
        viewModel.context.send(viewAction: .forceReloadTimelineCells)
        #expect(appSettings.timelineCellReloadRequestID == 1)
        
        viewModel.context.send(viewAction: .rebuildTimelineView)
        #expect(appSettings.timelineViewRebuildRequestID == 1)
    }
    
    @Test("The Sentry test action records the returned event identifier")
    func sentryTestEvent() {
        let appSettings = AppSettings.volatile()
        appSettings.analyticsConsentState = .optedIn
        let viewModel = DeveloperOptionsScreenViewModel(developerOptions: appSettings,
                                                        screenHook: AppHooks().developerOptionsScreenHook,
                                                        clientProxy: nil,
                                                        captureSentryTestEvent: { "test-event-id" })
        
        #expect(viewModel.context.viewState.isSentryEnabled)
        #expect(viewModel.context.viewState.sentryTestEventID == nil)
        viewModel.context.send(viewAction: .sendSentryTestEvent)
        #expect(viewModel.context.viewState.sentryTestEventID == "test-event-id")
    }
}
