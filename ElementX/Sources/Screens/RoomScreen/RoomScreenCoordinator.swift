//
// Copyright 2025 Element Creations Ltd.
// Copyright 2022-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial
// Please see LICENSE files in the repository root for full details.
//

import Combine
import Compound
import HTMLParser
import SwiftUI
import WysiwygComposer

struct RoomScreenCoordinatorParameters {
    let userSession: UserSessionProtocol
    let roomProxy: JoinedRoomProxyProtocol
    var focussedEvent: FocusEvent?
    var sharedText: String?
    let timelineController: TimelineControllerProtocol
    let mediaPlayerProvider: MediaPlayerProviderProtocol
    let emojiProvider: EmojiProviderProtocol
    let linkMetadataProvider: LinkMetadataProviderProtocol
    let completionSuggestionService: CompletionSuggestionServiceProtocol
    let appMediator: AppMediatorProtocol
    let analytics: AnalyticsServiceProtocol
    let composerDraftService: ComposerDraftServiceProtocol
    let timelineControllerFactory: TimelineControllerFactoryProtocol
    let userIndicatorController: UserIndicatorControllerProtocol
    var nitroRoomWidgetSessionStore: NitroRoomWidgetSessionStoreProtocol = NitroRoomWidgetSessionStore()
}

enum RoomScreenCoordinatorAction {
    case presentReportContent(itemID: TimelineItemIdentifier, senderID: String)
    case presentMediaUploadPicker(mode: MediaPickerScreenMode, caption: NSAttributedString)
    case presentMediaUploadPreviewScreen(mediaURLs: [URL], caption: NSAttributedString)
    case presentRoomDetails
    case presentLocationPicker
    case presentPollForm(mode: PollFormMode)
    case presentLocationViewer(StaticLocationData)
    case presentLiveLocationViewer(sender: TimelineItemSender?, initialLiveLocationShare: LiveLocationShare?)
    case presentExpressionPicker(mode: ExpressionPickerScreenMode, selectedEmojis: Set<String>, continuation: ExpressionPickerScreenContinuation)
    case presentRoomMemberDetails(userID: String)
    case presentMessageForwarding(forwardingPayload: MessageForwardingPayload)
    case presentPinnedEventsTimeline
    case presentResolveSendFailure(failure: TimelineItemSendFailure.VerifiedUser, sendHandle: SendHandleProxy)
    case presentKnockRequestsList
    case presentThreadList
    case presentNitroTasks(roomID: String, roomName: String)
    case presentNitroReminders(roomID: String, roomName: String)
    case presentNitroRoomWidgets([NitroRoomWidget], initialWidgetID: String?)
    case openSketchbook([NitroRoomWidget], NitroSketchImport)
    case navigateFromNitroRoomWidget(URL)
    case presentNitroWidgetAttachment(NitroRoomWidgetAttachmentPreview)
    case presentNitroTaskCreate(roomID: String)
    case presentThread(threadRootEventID: String, focussedEventID: String?)
    case presentRoom(roomID: String, via: [String])
}

final class RoomScreenCoordinator: CoordinatorProtocol {
    private var roomViewModel: RoomScreenViewModelProtocol
    private var timelineViewModel: TimelineViewModelProtocol
    private var composerViewModel: ComposerToolbarViewModelProtocol
    private let userSettings: UserSettings
    private let roomID: String
    private let userID: String
    private let soundTimelineController: TimelineControllerProtocol
    private let sketchDraftStore: NitroSketchDraftStore?
    private let nitroRoomWidgetSessionStore: NitroRoomWidgetSessionStoreProtocol
    
    private var cancellables = Set<AnyCancellable>()
    private var customEmojiPickerCancellable: AnyCancellable?
    private var nitroRoomWidgetCancellable: AnyCancellable?
    private var nitroRoomWidgetsCoordinator: NitroRoomWidgetsScreenCoordinator?
    private let nitroRoomWidgetPanelController = NitroRoomWidgetPanelController()
    
    private let actionsSubject: PassthroughSubject<RoomScreenCoordinatorAction, Never> = .init()
    var actions: AnyPublisher<RoomScreenCoordinatorAction, Never> {
        actionsSubject.eraseToAnyPublisher()
    }
    
    init(parameters: RoomScreenCoordinatorParameters) {
        userSettings = parameters.userSession.userSettings
        roomID = parameters.roomProxy.id
        userID = parameters.userSession.clientProxy.userID
        soundTimelineController = parameters.timelineController
        sketchDraftStore = (parameters.userSession.clientProxy as? NitroClientProxyProtocol)?.nitroSketchDraftStore
        nitroRoomWidgetSessionStore = parameters.nitroRoomWidgetSessionStore
        
        var selectedPinnedEventID: String?
        if let focussedEvent = parameters.focussedEvent {
            selectedPinnedEventID = focussedEvent.shouldSetPin ? focussedEvent.eventID : nil
        }
        
        roomViewModel = RoomScreenViewModel(userSession: parameters.userSession,
                                            roomProxy: parameters.roomProxy,
                                            initialSelectedPinnedEventID: selectedPinnedEventID,
                                            analyticsService: parameters.analytics,
                                            userIndicatorController: parameters.userIndicatorController)
        
        timelineViewModel = TimelineViewModel(roomProxy: parameters.roomProxy,
                                              focussedEventID: parameters.focussedEvent?.eventID,
                                              timelineController: parameters.timelineController,
                                              userSession: parameters.userSession,
                                              mediaPlayerProvider: parameters.mediaPlayerProvider,
                                              userIndicatorController: parameters.userIndicatorController,
                                              appMediator: parameters.appMediator,
                                              analyticsService: parameters.analytics,
                                              emojiProvider: parameters.emojiProvider,
                                              linkMetadataProvider: parameters.linkMetadataProvider,
                                              timelineControllerFactory: parameters.timelineControllerFactory)
        
        let wysiwygViewModel = WysiwygComposerViewModel(minHeight: ComposerConstant.minHeight,
                                                        maxCompressedHeight: ComposerConstant.maxHeight,
                                                        maxExpandedHeight: ComposerConstant.maxHeight,
                                                        parserStyle: .elementX)
        let composerViewModel = ComposerToolbarViewModel(initialText: parameters.sharedText,
                                                         roomProxy: parameters.roomProxy,
                                                         wysiwygViewModel: wysiwygViewModel,
                                                         completionSuggestionService: parameters.completionSuggestionService,
                                                         mediaProvider: parameters.userSession.mediaProvider,
                                                         mentionDisplayHelper: ComposerMentionDisplayHelper(timelineContext: timelineViewModel.context),
                                                         userSettings: parameters.userSession.userSettings,
                                                         analyticsService: parameters.analytics,
                                                         composerDraftService: parameters.composerDraftService,
                                                         emojiProvider: parameters.emojiProvider,
                                                         nitroTasksEnabled: NitroConfiguration.isEnabled && parameters.userSession.clientProxy is NitroClientProxyProtocol,
                                                         imagePackProvider: parameters.userSession.clientProxy.imagePackProvider(roomID: parameters.roomProxy.id))
        self.composerViewModel = composerViewModel
    }
    
    // MARK: - Public
    
    func start() {
        timelineViewModel.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .displayExpressionPicker(let mode, let selectedEmojis, let continuation):
                    actionsSubject.send(.presentExpressionPicker(mode: mode, selectedEmojis: selectedEmojis, continuation: continuation))
                case .openSketchbook(let widgets, let attachment):
                    actionsSubject.send(.openSketchbook(widgets, attachment))
                case .displayReportContent(let itemID, let senderID):
                    actionsSubject.send(.presentReportContent(itemID: itemID, senderID: senderID))
                case .displayCameraPicker:
                    actionsSubject.send(.presentMediaUploadPicker(mode: .init(source: .camera, selectionType: .multiple(galleryEnabled: userSettings.app.galleryEnabled)),
                                                                  caption: composerViewModel.context.plainComposerText))
                case .displayMediaPicker:
                    actionsSubject.send(.presentMediaUploadPicker(mode: .init(source: .photoLibrary, selectionType: .multiple(galleryEnabled: userSettings.app.galleryEnabled)),
                                                                  caption: composerViewModel.context.plainComposerText))
                case .displayDocumentPicker:
                    actionsSubject.send(.presentMediaUploadPicker(mode: .init(source: .documents(), selectionType: .multiple(galleryEnabled: userSettings.app.galleryEnabled)),
                                                                  caption: composerViewModel.context.plainComposerText))
                case .displayMediaPreview(let mediaPreviewViewModel):
                    roomViewModel.displayMediaPreview(mediaPreviewViewModel)
                case .displayLocationPicker:
                    actionsSubject.send(.presentLocationPicker)
                case .displayNewPollForm:
                    actionsSubject.send(.presentPollForm(mode: .new(topic: composerViewModel.context.plainComposerText.string)))
                case .displayEditPollForm(let eventID, let poll):
                    actionsSubject.send(.presentPollForm(mode: .edit(eventID: eventID, poll: poll)))
                case .displayMediaUploadPreviewScreen(let mediaURLs):
                    actionsSubject.send(.presentMediaUploadPreviewScreen(mediaURLs: mediaURLs,
                                                                         caption: composerViewModel.context.plainComposerText))
                case .displaySenderDetails(userID: let userID):
                    actionsSubject.send(.presentRoomMemberDetails(userID: userID))
                case .displayMessageForwarding(let forwardingPayload):
                    actionsSubject.send(.presentMessageForwarding(forwardingPayload: forwardingPayload))
                case .displayLocation(let location):
                    actionsSubject.send(.presentLocationViewer(location))
                case .displayLiveLocation(let sender, let initialLiveLocationShare):
                    actionsSubject.send(.presentLiveLocationViewer(sender: sender, initialLiveLocationShare: initialLiveLocationShare))
                case .displayResolveSendFailure(let failure, let sendHandle):
                    actionsSubject.send(.presentResolveSendFailure(failure: failure, sendHandle: sendHandle))
                case .displayThread(let itemID):
                    guard let eventID = itemID.eventID else {
                        fatalError("A thread root has always an eventID")
                    }
                    actionsSubject.send(.presentThread(threadRootEventID: eventID, focussedEventID: nil))
                case .composer(let action):
                    composerViewModel.process(timelineAction: action)
                case .hasScrolled(direction: let direction):
                    roomViewModel.timelineHasScrolled(direction: direction)
                case .displayRoom(let roomID, let via):
                    actionsSubject.send(.presentRoom(roomID: roomID, via: via))
                case .viewInRoomTimeline, .displayMediaDetails:
                    fatalError("The action: \(action) should not be sent to this coordinator")
                }
            }
            .store(in: &cancellables)
        
        composerViewModel.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                if case .attach(.customEmoji) = action {
                    presentCustomEmojiPicker()
                } else {
                    timelineViewModel.process(composerAction: action)
                }
            }
            .store(in: &cancellables)
        
        setupRoomViewModelActions()
        
        // Loading the draft requires the subscriptions to be set up first otherwise
        // the room won't be be able to propagate the information to the composer.
        composerViewModel.start()
    }
    
    private func setupRoomViewModelActions() {
        roomViewModel.actions
            .sink { [weak self] action in
                guard let self else { return }
                
                switch action {
                case .focusEvent(eventID: let eventID):
                    focusOnEvent(FocusEvent(eventID: eventID, shouldSetPin: false))
                case .displayPinnedEventsTimeline:
                    actionsSubject.send(.presentPinnedEventsTimeline)
                case .displayRoomDetails:
                    actionsSubject.send(.presentRoomDetails)
                case .removeComposerFocus:
                    composerViewModel.process(timelineAction: .removeFocus)
                case .displayKnockRequests:
                    actionsSubject.send(.presentKnockRequestsList)
                case .displayRoom(let roomID, let via):
                    actionsSubject.send(.presentRoom(roomID: roomID, via: via))
                case .displayMessageForwarding(let forwardingPayload):
                    actionsSubject.send(.presentMessageForwarding(forwardingPayload: forwardingPayload))
                case .displayThreadList:
                    actionsSubject.send(.presentThreadList)
                case .displayNitroTasks(let roomID, let roomName):
                    actionsSubject.send(.presentNitroTasks(roomID: roomID, roomName: roomName))
                case .displayNitroReminders(let roomID, let roomName):
                    actionsSubject.send(.presentNitroReminders(roomID: roomID, roomName: roomName))
                case .displayNitroRoomWidgets(let widgets):
                    actionsSubject.send(.presentNitroRoomWidgets(widgets, initialWidgetID: nil))
                case .displayPrimaryNitroRoomWidget(let widgets):
                    let activeWidgetID = nitroRoomWidgetsCoordinator?.context.viewState.destination.widgetID
                    let initialWidgetID = activeWidgetID ?? nitroRoomWidgetSessionStore.primaryWidgetID(in: widgets)
                    actionsSubject.send(.presentNitroRoomWidgets(widgets, initialWidgetID: initialWidgetID))
                case .displayThread(let threadRootEventID, let focussedEventID):
                    actionsSubject.send(.presentThread(threadRootEventID: threadRootEventID, focussedEventID: focussedEventID))
                case .stopLiveLocationSharing:
                    Task { [weak self] in await self?.timelineViewModel.stopLiveLocationSharing() }
                case .displayLiveLocation:
                    actionsSubject.send(.presentLiveLocationViewer(sender: nil, initialLiveLocationShare: nil))
                }
            }
            .store(in: &cancellables)
    }
    
    func focusOnEvent(_ focussedEvent: FocusEvent) {
        let eventID = focussedEvent.eventID
        if focussedEvent.shouldSetPin {
            roomViewModel.setSelectedPinnedEventID(eventID)
        }
        Task { await timelineViewModel.focusOnEvent(eventID: eventID) }
    }
    
    /// Sets the banner to selection to a specific event ID, even if not visible in the main timeline (like a threaded event).
    func setSelectedPin(eventID: String) {
        roomViewModel.setSelectedPinnedEventID(eventID)
    }
    
    func shareText(_ string: String) {
        composerViewModel.process(timelineAction: .setMode(mode: .default)) // Make sure we're not e.g. replying.
        composerViewModel.process(timelineAction: .setText(plainText: string, htmlText: nil))
        composerViewModel.process(timelineAction: .setFocus)
    }
    
    func presentNitroRoomWidgets(_ widgets: [NitroRoomWidget],
                                 colorScheme: ColorScheme,
                                 initialWidgetID: String? = nil,
                                 restoring session: NitroRoomWidgetSession? = nil,
                                 sketchImport: NitroSketchImport? = nil,
                                 driverFactory: @escaping () -> NitroRoomWidgetDriverProtocol?) {
        guard !widgets.isEmpty else { return }
        if let sketchImport, let coordinator = nitroRoomWidgetsCoordinator,
           coordinator.offerSketchImport(sketchImport) {
            let layout = nitroRoomWidgetPanelController.layout.revealingDrawing
            nitroRoomWidgetPanelController.setLayout(layout)
            nitroRoomWidgetSessionStore.setSession(.init(widgetID: NitroRoomWidgetAttachmentBridge.widgetID, layout: layout), for: roomID)
            return
        }
        
        if nitroRoomWidgetPanelController.isPresented {
            nitroRoomWidgetSessionStore.setPreferredLayout(nitroRoomWidgetPanelController.layout, for: roomID)
        }
        tearDownNitroRoomWidgets()
        let coordinator = NitroRoomWidgetsScreenCoordinator(parameters: .init(widgets: widgets,
                                                                              initialWidgetID: session?.widgetID ?? initialWidgetID,
                                                                              colorScheme: colorScheme,
                                                                              driverFactory: driverFactory,
                                                                              draftStore: sketchDraftStore, roomID: roomID,
                                                                              sketchImport: sketchImport))
        nitroRoomWidgetsCoordinator = coordinator
        nitroRoomWidgetCancellable = coordinator.actionsPublisher
            .sink { [weak self] action in
                guard let self else { return }
                switch action {
                case .dismiss:
                    dismissNitroRoomWidgets()
                case .navigate(let url):
                    suspendNitroRoomWidgets()
                    actionsSubject.send(.navigateFromNitroRoomWidget(url))
                case .attachment(let preview):
                    actionsSubject.send(.presentNitroWidgetAttachment(preview))
                }
            }
        coordinator.start()
        let preferredLayout = session?.layout ?? nitroRoomWidgetSessionStore.preferredLayout(for: roomID) ?? .full
        let layout = sketchImport == nil ? preferredLayout : preferredLayout.revealingDrawing
        nitroRoomWidgetPanelController.present(context: coordinator.context,
                                               layout: layout,
                                               flexibleFraction: nitroRoomWidgetSessionStore.flexibleFraction(for: roomID),
                                               placement: nitroRoomWidgetSessionStore.preferredPlacement(for: roomID),
                                               onPlacementChange: { [weak self] placement in
                                                   guard let self else { return }
                                                   nitroRoomWidgetSessionStore.setPreferredPlacement(placement, for: roomID)
                                               },
                                               onLayoutChange: { [weak self] layout in
                                                   guard let self else { return }
                                                   nitroRoomWidgetSessionStore.setSession(.init(widgetID: coordinator.context.viewState.destination.widgetID, layout: layout), for: roomID)
                                               })
        nitroRoomWidgetSessionStore.setSession(.init(widgetID: coordinator.context.viewState.destination.widgetID,
                                                     layout: layout),
                                               for: roomID)
    }
    
    func applySketchAfterSend(_ action: NitroRoomWidgetAttachmentBridge.AfterSend) {
        guard nitroRoomWidgetsCoordinator?.context.viewState.destination.widgetID == NitroRoomWidgetAttachmentBridge.widgetID,
              nitroRoomWidgetPanelController.isPresented else { return }
        switch action {
        case .keep: break
        case .close: dismissNitroRoomWidgets()
        case .half:
            nitroRoomWidgetPanelController.setLayout(.half)
            nitroRoomWidgetSessionStore.setSession(.init(widgetID: NitroRoomWidgetAttachmentBridge.widgetID, layout: .half), for: roomID)
        }
    }
    
    func clearMessageSelection() {
        timelineViewModel.clearMessageSelection()
    }
    
    func stop() {
        suspendNitroRoomWidgets()
        timelineViewModel.stop()
        composerViewModel.stop()
        roomViewModel.stop()
    }
    
    private func dismissNitroRoomWidgets() {
        nitroRoomWidgetSessionStore.setPreferredLayout(nitroRoomWidgetPanelController.layout, for: roomID)
        nitroRoomWidgetSessionStore.removeSession(for: roomID)
        tearDownNitroRoomWidgets()
    }
    
    private func suspendNitroRoomWidgets() {
        if let nitroRoomWidgetsCoordinator {
            nitroRoomWidgetSessionStore.setSession(.init(widgetID: nitroRoomWidgetsCoordinator.context.viewState.destination.widgetID,
                                                         layout: nitroRoomWidgetPanelController.layout),
                                                   for: roomID)
        }
        tearDownNitroRoomWidgets()
    }
    
    private func tearDownNitroRoomWidgets() {
        nitroRoomWidgetPanelController.dismiss()
        nitroRoomWidgetsCoordinator?.stop()
        nitroRoomWidgetsCoordinator = nil
        nitroRoomWidgetCancellable = nil
    }
    
    private func presentCustomEmojiPicker() {
        let (stream, continuation) = AsyncStream<ExpressionPickerItem>.makeStream()
        actionsSubject.send(.presentExpressionPicker(mode: .reaction, selectedEmojis: [], continuation: continuation))
        
        customEmojiPickerCancellable = Task { [weak self] in
            for await emoji in stream {
                self?.composerViewModel.sendEmoji(emoji)
            }
        }
        .asCancellable()
    }
    
    func toPresentable() -> AnyView {
        let nitroGIFPickerConfiguration = NitroConfiguration.giphyAPIKey.map { apiKey in
            NitroGIFPickerPresentationConfiguration(userID: userID,
                                                    serviceConfiguration: .init(apiKey: apiKey, rating: .pg13, resultLimit: 24), onSelected: { [weak self] url in
                                                        guard let self else { return }
                                                        actionsSubject.send(.presentMediaUploadPreviewScreen(mediaURLs: [url],
                                                                                                             caption: composerViewModel.context.plainComposerText))
                                                    }, sendSound: { [weak self] url, clip, replyEventID in
                                                        guard let self else { return false }
                                                        return await NitroSoundUpload().send(url: url, clip: clip, replyEventID: replyEventID, timeline: soundTimelineController)
                                                    })
        }
        let composerToolbar = ComposerToolbar(context: composerViewModel.context,
                                              onCreateNitroTask: { [weak self] in
                                                  guard let self else { return }
                                                  actionsSubject.send(.presentNitroTaskCreate(roomID: roomID))
                                              },
                                              nitroGIFPickerConfiguration: nitroGIFPickerConfiguration)
        
        return AnyView(RoomScreen(context: roomViewModel.context,
                                  timelineContext: timelineViewModel.context,
                                  composerToolbar: composerToolbar,
                                  nitroRoomWidgetPanelController: nitroRoomWidgetPanelController))
    }
}

enum ComposerConstant {
    static let minHeight: CGFloat = 22
    static let maxHeight: CGFloat = 250
    static let allowedHeightRange = minHeight...maxHeight
    static let translationThreshold: CGFloat = 60
}
