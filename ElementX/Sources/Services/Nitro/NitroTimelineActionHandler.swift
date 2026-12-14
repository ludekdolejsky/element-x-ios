//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation
import UniformTypeIdentifiers

final class NitroTimelineActionHandler {
    private let roomProxy: JoinedRoomProxyProtocol
    private let timelineController: TimelineControllerProtocol
    private let userSession: UserSessionProtocol
    private let clientProxy: NitroClientProxyProtocol
    private let voiceMessageRecorder: VoiceMessageRecorderProtocol
    private let userIndicatorController: UserIndicatorControllerProtocol
    private let appSettings: AppSettings
    private let transcriptionService: NitroTranscriptionServiceProtocol
    private let reminderService: NitroReminderServiceProtocol
    private let sendAction: @MainActor (TimelineInteractionHandlerAction) -> Void
    private let didFinishCurrentVoiceMessage: @MainActor () -> Void
    
    private var reminderTask: Task<Void, Never>?
    private var reminderTaskID: UUID?
    private var taskCreateTask: Task<Void, Never>?
    private var taskCreateTaskID: UUID?
    private var transcriptionTask: Task<Void, Never>?
    private var transcriptionTaskID: UUID?
    @CancellableTask private var sketchImportTask: Task<Void, Never>?
    @CancellableTask private var sketchTapTask: Task<Bool, Never>?
    
    init(roomProxy: JoinedRoomProxyProtocol,
         timelineController: TimelineControllerProtocol,
         userSession: UserSessionProtocol,
         clientProxy: NitroClientProxyProtocol,
         voiceMessageRecorder: VoiceMessageRecorderProtocol,
         userIndicatorController: UserIndicatorControllerProtocol,
         appSettings: AppSettings,
         transcriptionService: NitroTranscriptionServiceProtocol,
         reminderService: NitroReminderServiceProtocol,
         sendAction: @escaping @MainActor (TimelineInteractionHandlerAction) -> Void,
         didFinishCurrentVoiceMessage: @escaping @MainActor () -> Void) {
        self.roomProxy = roomProxy
        self.timelineController = timelineController
        self.userSession = userSession
        self.clientProxy = clientProxy
        self.voiceMessageRecorder = voiceMessageRecorder
        self.userIndicatorController = userIndicatorController
        self.appSettings = appSettings
        self.transcriptionService = transcriptionService
        self.reminderService = reminderService
        self.sendAction = sendAction
        self.didFinishCurrentVoiceMessage = didFinishCurrentVoiceMessage
    }
    
    func handleMenuAction(_ action: TimelineItemMenuAction, item: EventBasedTimelineItemProtocol) {
        switch action {
        case .addTask: presentTaskCreate(for: item)
        case .remindMe: presentReminderCreate(for: item)
        case .transcribeAudio, .transcribeAudioToThread:
            transcribeTimelineAudio(itemID: item.id, sendToThread: action == .transcribeAudioToThread)
        case .openSketchbook: openSketchbook(itemID: item.id)
        default: break
        }
    }
    
    func presentReminderCreate(for item: EventBasedTimelineItemProtocol) {
        guard let eventID = item.id.eventID else {
            sendAction(.displayErrorToast(UntranslatedL10n.errorReminderRequestFailedIos))
            return
        }
        
        reminderTask?.cancel()
        let taskID = UUID()
        reminderTaskID = taskID
        reminderTask = Task { [weak self] in
            guard let self else { return }
            defer { finishReminderTask(taskID: taskID) }
            
            let threadRootID: String?
            if let activeThreadRootID = timelineController.timelineKind.threadRootEventID {
                threadRootID = activeThreadRootID
            } else if case let .success(event) = await roomProxy.loadOrFetchEventDetails(for: eventID) {
                threadRootID = event.threadRootEventId()
            } else {
                threadRootID = nil
            }
            guard !Task.isCancelled else { return }
            
            let viewModel = NitroReminderCreateScreenViewModel(eventID: eventID,
                                                               threadRootID: threadRootID,
                                                               roomProxy: roomProxy,
                                                               clientProxy: clientProxy,
                                                               reminderService: reminderService,
                                                               userIndicatorController: userIndicatorController)
            sendAction(.showNitroReminderCreate(viewModel))
        }
    }
    
    func presentTaskCreate(for item: EventBasedTimelineItemProtocol) {
        guard let eventID = item.id.eventID else {
            sendAction(.displayErrorToast(UntranslatedL10n.errorNitroTaskRequestFailedIos))
            return
        }
        
        taskCreateTask?.cancel()
        let taskID = UUID()
        taskCreateTaskID = taskID
        taskCreateTask = Task { [weak self] in
            guard let self else { return }
            defer { finishTaskCreateTask(taskID: taskID) }
            
            let threadRootID: String?
            if let activeThreadRootID = timelineController.timelineKind.threadRootEventID {
                threadRootID = activeThreadRootID
            } else if case let .success(event) = await roomProxy.loadOrFetchEventDetails(for: eventID) {
                threadRootID = event.threadRootEventId()
            } else {
                threadRootID = nil
            }
            guard !Task.isCancelled else { return }
            
            let permalink: String?
            if case let .success(value) = await roomProxy.eventPermalink(eventID) {
                permalink = value.absoluteString
            } else {
                permalink = nil
            }
            guard !Task.isCancelled else { return }
            
            let sourceText = item.timelineMenuDescription
            let debugInfo = timelineController.debugInfo(for: item.id)
            let mentionedUserIDs = NitroTaskEventParser.mentionedUserIDs(from: debugInfo.latestEditJSON ?? debugInfo.originalJSON)
            let joinedUserIDs = Set(roomProxy.membersPublisher.value.map(\.userID))
            let joinedMentions = Set(mentionedUserIDs.filter(joinedUserIDs.contains))
            let suggestedAssigneeID = joinedMentions.count == 1 ? joinedMentions.first : nil
            let draft = NitroTaskCreateDraft(title: NitroTaskEventParser.normalizedTitle(sourceText),
                                             description: NitroTaskEventParser.normalizedDescription(sourceText),
                                             fixedRoomID: roomProxy.id,
                                             initialRoomID: nil,
                                             suggestedAssigneeID: suggestedAssigneeID,
                                             origin: .init(roomID: roomProxy.id,
                                                           eventID: eventID,
                                                           threadRootID: threadRootID,
                                                           permalink: permalink))
            let viewModel = NitroTaskCreateScreenViewModel(taskService: clientProxy.nitroTaskService,
                                                           draft: draft,
                                                           userIndicatorController: userIndicatorController)
            sendAction(.showNitroTaskCreate(viewModel))
        }
    }
    
    func openSketchbook(itemID: TimelineItemIdentifier) {
        sketchImportTask = Task { [weak self] in
            guard let self else { return }
            if await !openSketchbookIfAvailable(itemID: itemID), !Task.isCancelled {
                sendAction(.displayErrorToast(UntranslatedL10n.errorOpenSketchbookIos))
            }
        }
    }
    
    /// Opens a recognized drawing, leaving ordinary images on the standard media path.
    func openSketchbookIfAvailable(itemID: TimelineItemIdentifier) async -> Bool {
        let task = Task { [weak self] in
            guard let self else { return true }
            return await loadSketchbookDrawing(itemID: itemID)
        }
        sketchTapTask = task
        return await task.value
    }
    
    private func loadSketchbookDrawing(itemID: TimelineItemIdentifier) async -> Bool {
        guard !Task.isCancelled else { return true }
        let widgets = (roomProxy as? NitroRoomWidgetRoomProxyProtocol)?.nitroRoomWidgetsPublisher.value ?? []
        guard widgets.contains(where: { $0.id == NitroRoomWidgetAttachmentBridge.widgetID }),
              let item = timelineController.timelineItems.firstUsingStableID(itemID) as? EventBasedMessageTimelineItemProtocol,
              let attachment = NitroSketchImport.attachment(for: item) else {
            return false
        }
        let indicatorID = UUID().uuidString
        userIndicatorController.submitIndicator(.init(id: indicatorID, type: .toast,
                                                      title: UntranslatedL10n.commonLoadingDrawingIos, persistent: true))
        defer { userIndicatorController.retractIndicatorWithId(indicatorID) }
        guard case let .success(handle) = await userSession.mediaProvider.loadFileFromSource(attachment.source, filename: attachment.filename),
              let url = handle.url, !Task.isCancelled else {
            return Task.isCancelled
        }
        do {
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= NitroSketchLimits.sceneBytes else {
                throw CocoaError(.fileReadTooLarge)
            }
            let drawing = try NitroSketchImport(data: Data(contentsOf: url))
            guard !Task.isCancelled else { return true }
            sendAction(.openSketchbook(widgets, drawing))
            return true
        } catch {
            return Task.isCancelled
        }
    }
    
    func transcribeCurrentVoiceMessage() {
        guard canStartAudioTranscription else {
            sendAction(.requestNitroAudioTranscriptionConsent(.currentVoiceMessage))
            return
        }
        
        startCurrentVoiceMessageTranscription()
    }
    
    func confirmAudioTranscription(_ request: NitroAudioTranscriptionRequest) {
        appSettings.hasAcknowledgedAudioTranscriptionWarning = true
        
        switch request {
        case .currentVoiceMessage:
            startCurrentVoiceMessageTranscription()
        case .timeline(let itemID, let sendToThread):
            startTimelineAudioTranscription(itemID: itemID, sendToThread: sendToThread)
        }
    }
    
    func transcribeTimelineAudio(itemID: TimelineItemIdentifier, sendToThread: Bool) {
        guard canStartAudioTranscription else {
            sendAction(.requestNitroAudioTranscriptionConsent(.timeline(itemID: itemID, sendToThread: sendToThread)))
            return
        }
        
        startTimelineAudioTranscription(itemID: itemID, sendToThread: sendToThread)
    }
    
    func sendTranscriptToThread(_ info: NitroTranscriptInfo) async {
        guard await sendTranscriptToThread(info.text, replyingTo: info.itemID) else {
            sendAction(.displayErrorToast(UntranslatedL10n.errorAudioTranscriptionFailedIos))
            return
        }
    }
    
    func cancelAll() {
        sketchImportTask = nil
        sketchTapTask = nil
        reminderTaskID = nil
        reminderTask?.cancel()
        reminderTask = nil
        taskCreateTaskID = nil
        taskCreateTask?.cancel()
        taskCreateTask = nil
        transcriptionTaskID = nil
        transcriptionTask?.cancel()
        transcriptionTask = nil
    }
    
    private func startCurrentVoiceMessageTranscription() {
        startTranscription { [weak self] in
            await self?.performTranscribeCurrentVoiceMessage()
        }
    }
    
    private func performTranscribeCurrentVoiceMessage() async {
        guard !Task.isCancelled else { return }
        guard let audioPlayerState = voiceMessageRecorder.previewAudioPlayerState,
              let recordingURL = voiceMessageRecorder.recordingURL else {
            sendAction(.displayErrorToast(UntranslatedL10n.errorAudioTranscriptionFailedIos))
            return
        }
        
        sendAction(.composer(action: .setMode(mode: .previewVoiceMessage(state: audioPlayerState,
                                                                         waveform: .url(recordingURL),
                                                                         isUploading: true))))
        await voiceMessageRecorder.stopPlayback()
        guard !Task.isCancelled else { return }
        
        switch await transcribeAudioFile(at: recordingURL,
                                         filename: recordingURL.lastPathComponent,
                                         contentType: "audio/mp4") {
        case .success(let transcript):
            guard !Task.isCancelled else { return }
            // End the busy preview before discarding it so the composer restores its saved reply.
            sendAction(.composer(action: .setMode(mode: .previewVoiceMessage(state: audioPlayerState,
                                                                             waveform: .url(recordingURL),
                                                                             isUploading: false))))
            sendAction(.composer(action: .setMode(mode: .default)))
            sendAction(.composer(action: .setText(plainText: transcript, htmlText: nil)))
            sendAction(.composer(action: .setFocus))
            didFinishCurrentVoiceMessage()
            await voiceMessageRecorder.deleteRecording()
        case .failure(let error):
            guard !Task.isCancelled, error != .cancelled else { return }
            sendAction(.composer(action: .setMode(mode: .previewVoiceMessage(state: audioPlayerState,
                                                                             waveform: .url(recordingURL),
                                                                             isUploading: false))))
            sendAction(.displayErrorToast(UntranslatedL10n.errorAudioTranscriptionFailedIos))
        }
    }
    
    private func startTimelineAudioTranscription(itemID: TimelineItemIdentifier, sendToThread: Bool) {
        startTranscription { [weak self] in
            await self?.performTranscribeTimelineAudio(itemID: itemID, sendToThread: sendToThread)
        }
    }
    
    // swiftlint:disable:next cyclomatic_complexity
    private func performTranscribeTimelineAudio(itemID: TimelineItemIdentifier, sendToThread: Bool) async {
        guard !Task.isCancelled else { return }
        guard let item = timelineController.timelineItems.firstUsingStableID(itemID) as? EventBasedMessageTimelineItemProtocol,
              let content = audioContent(from: item),
              let source = content.source else {
            sendAction(.displayErrorToast(UntranslatedL10n.errorAudioTranscriptionFailedIos))
            return
        }
        
        let indicatorID = UUID().uuidString
        userIndicatorController.submitIndicator(.init(id: indicatorID,
                                                      type: .modal,
                                                      title: UntranslatedL10n.commonTranscribingAudioIos,
                                                      persistent: true))
        defer {
            userIndicatorController.retractIndicatorWithId(indicatorID)
        }
        
        guard case let .success(fileHandle) = await userSession.mediaProvider.loadFileFromSource(source, filename: content.filename),
              let fileURL = fileHandle.url else {
            guard !Task.isCancelled else { return }
            sendAction(.displayErrorToast(UntranslatedL10n.errorAudioTranscriptionFailedIos))
            return
        }
        guard !Task.isCancelled else { return }
        
        let result = await transcribeAudioFile(at: fileURL,
                                               filename: content.filename,
                                               contentType: content.contentType?.preferredMIMEType ?? "application/octet-stream")
        guard !Task.isCancelled else { return }
        guard case let .success(transcript) = result else {
            guard result != .failure(.cancelled) else { return }
            sendAction(.displayErrorToast(UntranslatedL10n.errorAudioTranscriptionFailedIos))
            return
        }
        
        if sendToThread {
            guard await sendTranscriptToThread(transcript, replyingTo: itemID) else {
                guard !Task.isCancelled else { return }
                sendAction(.displayErrorToast(UntranslatedL10n.errorAudioTranscriptionFailedIos))
                return
            }
        } else {
            guard !Task.isCancelled else { return }
            sendAction(.showNitroTranscript(.init(itemID: itemID, text: transcript)))
        }
    }
    
    private func transcribeAudioFile(at fileURL: URL,
                                     filename: String,
                                     contentType: String) async -> Result<String, NitroTranscriptionError> {
        guard !Task.isCancelled else { return .failure(.cancelled) }
        guard let homeserverURL = URL(string: clientProxy.homeserver),
              case let .success(openIDToken) = await clientProxy.requestOpenIDToken() else {
            if Task.isCancelled {
                return .failure(.cancelled)
            }
            return .failure(.invalidResponse)
        }
        guard !Task.isCancelled else { return .failure(.cancelled) }
        
        return await transcriptionService.transcribeAudio(at: fileURL,
                                                          filename: filename,
                                                          contentType: contentType,
                                                          homeserverURL: homeserverURL,
                                                          openIDToken: openIDToken)
    }
    
    private func startTranscription(_ operation: @escaping @MainActor () async -> Void) {
        guard transcriptionTask == nil else { return }
        
        let taskID = UUID()
        transcriptionTaskID = taskID
        transcriptionTask = Task { [weak self] in
            guard !Task.isCancelled else {
                self?.finishTranscription(taskID: taskID)
                return
            }
            await operation()
            self?.finishTranscription(taskID: taskID)
        }
    }
    
    private var canStartAudioTranscription: Bool {
        !roomProxy.infoPublisher.value.isEncrypted || appSettings.hasAcknowledgedAudioTranscriptionWarning
    }
    
    private func finishReminderTask(taskID: UUID) {
        guard reminderTaskID == taskID else { return }
        reminderTaskID = nil
        reminderTask = nil
    }
    
    private func finishTaskCreateTask(taskID: UUID) {
        guard taskCreateTaskID == taskID else { return }
        taskCreateTaskID = nil
        taskCreateTask = nil
    }
    
    private func finishTranscription(taskID: UUID) {
        guard transcriptionTaskID == taskID else { return }
        transcriptionTaskID = nil
        transcriptionTask = nil
    }
    
    private func sendTranscriptToThread(_ transcript: String, replyingTo itemID: TimelineItemIdentifier) async -> Bool {
        guard let eventID = itemID.eventID else { return false }
        
        let rootEventID: String
        if let activeThreadRootEventID = timelineController.timelineKind.threadRootEventID {
            rootEventID = activeThreadRootEventID
        } else if case let .success(event) = await roomProxy.loadOrFetchEventDetails(for: eventID) {
            rootEventID = event.threadRootEventId() ?? eventID
        } else {
            return false
        }
        
        guard case let .success(threadTimeline) = await roomProxy.threadTimeline(eventID: rootEventID) else {
            return false
        }
        
        let plainText = "Transcript:\n\(transcript)"
        let html = "<strong>Transcript</strong><br />\(escapedHTML(transcript).replacingOccurrences(of: "\n", with: "<br />"))"
        switch await threadTimeline.sendMessage(plainText,
                                                html: html,
                                                inReplyToEventID: eventID,
                                                intentionalMentions: .empty) {
        case .success:
            return true
        case .failure:
            return false
        }
    }
    
    private func audioContent(from item: EventBasedMessageTimelineItemProtocol) -> AudioRoomTimelineItemContent? {
        switch item.contentType {
        case .audio(let content), .voice(let content):
            content
        default:
            nil
        }
    }
    
    private func escapedHTML(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
