//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Foundation

enum DeveloperOptionsScreenViewModelAction {
    case clearCache
}

struct DeveloperOptionsScreenViewState: BindableState {
    let screenHook: DeveloperOptionsScreenHookProtocol
    var storeSizes: [StoreSize]?
    var sentryTestEventID: String?
    let isSentryEnabled: Bool
    let shouldShowClearCache: Bool
    let isSignedIn: Bool
    
    var bindings: DeveloperOptionsScreenViewStateBindings
    
    struct StoreSize: Identifiable {
        let name: String
        let size: String
        
        var id: String {
            name + size
        }
    }
}

@dynamicMemberLookup
struct DeveloperOptionsScreenViewStateBindings {
    private let developerOptions: DeveloperOptionsProtocol
    
    init(developerOptions: DeveloperOptionsProtocol) {
        self.developerOptions = developerOptions
    }
    
    subscript<Setting>(dynamicMember keyPath: ReferenceWritableKeyPath<DeveloperOptionsProtocol, Setting>) -> Setting {
        get { developerOptions[keyPath: keyPath] }
        set { developerOptions[keyPath: keyPath] = newValue }
    }
}

enum DeveloperOptionsScreenViewAction {
    case clearCache
    case markAllRoomsAsRead
    case forceReloadTimelineCells
    case rebuildTimelineView
    case sendSentryTestEvent
    case triggerSentryTestCrash
}

protocol DeveloperOptionsProtocol: AnyObject {
    var logLevel: LogLevel { get set }
    var traceLogPacks: Set<TraceLogPack> { get set }
    
    var enableOnlySignedDeviceIsolationMode: Bool { get set }
    var hideQuietNotificationAlerts: Bool { get set }
    var focusEventOnNotificationTap: Bool { get set }
    
    var elementCallBaseURLOverride: URL? { get set }
    
    var fuzzyRoomListSearchEnabled: Bool { get set }
    var lowPriorityFilterEnabled: Bool { get set }
    var mentionsFilterEnabled: Bool { get set }
    var prominentInvitesFilterEnabled: Bool { get set }
    
    var viewSourceEnabled: Bool { get set }
    var unencryptedRoomsLinkPreviewsEnabled: Bool { get set }
    var encryptedRoomsLinkPreviewsMode: LinkPreviewMode { get set }
    var jumpToReadMarkerEnabled: Bool { get set }
    
    var timelineDiagnosticsEnabled: Bool { get set }
    var timelineAnimationsDisabled: Bool { get set }
    var topBannerCompositingDisabled: Bool { get set }
    var timelineCellReloadRequestID: Int { get set }
    var timelineViewRebuildRequestID: Int { get set }
    
    var linkNewDeviceEnabled: Bool { get set }
    var globalSearchEnabled: Bool { get set }
    var permalinkType: PermalinkType? { get set }
    var defaultPermalinkType: PermalinkType { get }
    
    var analyticsConsentState: AnalyticsConsentState { get set }
    var multiAccountEnabled: Bool { get set }
    var multiAccountEnabledPublisher: AnyPublisher<Bool, Never> { get }
    var hasSeenMultiAccountAnnouncement: Bool { get set }
    var hasSeenMultiAccountGestureBanner: Bool { get set }
    
    var snowEnabled: Bool { get set }
}

extension DeveloperOptionsProtocol {
    /// Whether permalinks are generated as `matrix:` URIs, reflecting the default until toggled.
    var usesMatrixURIPermalinkType: Bool {
        get { (permalinkType ?? defaultPermalinkType) == .uri }
        set { permalinkType = newValue ? .uri : .matrixTo }
    }
}

extension AppSettings: DeveloperOptionsProtocol { }
