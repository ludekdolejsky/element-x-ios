//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import AVFoundation
import Combine
@testable import ElementX
import Foundation
import Synchronization
import Testing

@MainActor
struct AudioRecorderTests {
    private var audioRecorder: AudioRecorder!
    private var audioSessionMock: AudioSessionMock!
    
    init() async {
        audioSessionMock = AudioSessionMock()
        audioSessionMock.requestRecordPermissionClosure = { completion in
            completion(true)
        }
        audioRecorder = AudioRecorder(audioSession: audioSessionMock)
    }
    
    @Test
    func configurationChangesAreScopedToRecordingEngine() {
        let recordingEngine = AVAudioEngine()
        let callEngine = AVAudioEngine()
        var changes = 0
        let subscription = AudioRecorder.configurationChanges(for: recordingEngine).sink { _ in changes += 1 }
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: callEngine)
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: nil)
        #expect(changes == 0)
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: recordingEngine)
        #expect(changes == 1)
        subscription.cancel()
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: recordingEngine)
        #expect(changes == 1)
    }
    
    @Test
    func resumeDrainsRestartConfigurationChangesBeforeRecording() throws {
        let queue = DispatchQueue(label: "AudioRecorderTests.resume")
        let engine = AVAudioEngine()
        let recording = Mutex(false)
        let stops = Mutex(0)
        let subscription = AudioRecorder.configurationChanges(for: engine)
            .receive(on: queue)
            .sink { @Sendable _ in
                if recording.withLock({ $0 }) {
                    stops.withLock { $0 += 1 }
                }
            }
        try queue.sync {
            try AudioRecorder.resumeAfterInterruption(on: queue, restart: {
                NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
                NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
            }, completion: {
                recording.withLock { $0 = true }
            })
        }
        queue.sync { }
        #expect(recording.withLock { $0 })
        #expect(stops.withLock { $0 } == 0)
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: engine)
        queue.sync { }
        #expect(stops.withLock { $0 } == 1)
        subscription.cancel()
    }
    
    @Test
    func failedRestartDoesNotCompleteResume() {
        let queue = DispatchQueue(label: "AudioRecorderTests.failedResume")
        let resumed = Mutex(false)
        #expect(throws: AudioRecorderError.audioEngineFailure) {
            try AudioRecorder.resumeAfterInterruption(on: queue, restart: {
                throw AudioRecorderError.audioEngineFailure
            }, completion: {
                resumed.withLock { $0 = true }
            })
        }
        queue.sync { }
        #expect(!resumed.withLock { $0 })
    }
    
    @Test
    func duplicateStopsEmitOnlyOneAction() async {
        let stops = Mutex(0)
        let subscription = audioRecorder.actions.sink { @Sendable action in
            if case .didStopRecording = action {
                stops.withLock { $0 += 1 }
            }
        }
        await audioRecorder.stopRecording()
        await audioRecorder.stopRecording()
        await audioRecorder.stopRecording()
        #expect(stops.withLock { $0 } == 1)
        subscription.cancel()
    }
    
    @Test
    mutating func recordWithoutPermission() async throws {
        audioSessionMock.requestRecordPermissionClosure = { completion in
            completion(false)
        }
        
        let deferred = deferFulfillment(audioRecorder.actions) { action in
            switch action {
            case .didFailWithError(.recordPermissionNotGranted):
                return true
            default:
                return false
            }
        }
        let url = URL.temporaryDirectory.appendingPathComponent("test-voice-message").appendingPathExtension("m4a")
        await audioRecorder.record(audioFileURL: url)
        try await deferred.fulfill()
        #expect(!audioRecorder.isRecording)
    }
}
