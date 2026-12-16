// Copyright 2026 Nitrovery
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial

import Combine
import Compound
import SwiftUI

struct NitroSoundPickerState: BindableState {
    var clips = [NitroSoundClip]()
    var busy = false
    var failed = false
    var packName = ""
    var bindings = NitroSoundPickerBindings()
}

struct NitroSoundPickerBindings {
    var query = ""
}

enum NitroSoundPickerAction {
    case load
    case preview(NitroSoundClip)
    case send(NitroSoundClip)
    case stop
}

final class NitroSoundPickerViewModel: StateStoreViewModelV2<NitroSoundPickerState, NitroSoundPickerAction> {
    private let service: any NitroSoundServiceProtocol
    private let player: AudioPlayerProtocol
    private let send: (URL, NitroSoundClip) async -> Bool
    private let onSent: () -> Void
    private var task: Task<Void, Never>?
    private var directory: URL?
    private var isSending = false
    
    init(service: any NitroSoundServiceProtocol = NitroSoundService(),
         player: AudioPlayerProtocol = AudioPlayer(),
         send: @escaping (URL, NitroSoundClip) async -> Bool,
         onSent: @escaping () -> Void,
         initialState: NitroSoundPickerState = .init()) {
        self.service = service
        self.player = player
        self.send = send
        self.onSent = onSent
        super.init(initialViewState: initialState)
    }
    
    override func process(viewAction: NitroSoundPickerAction) {
        switch viewAction {
        case .load:
            guard state.clips.isEmpty, !state.busy else { return }
            run {
                let catalog = try await self.service.catalog()
                self.state.clips = catalog.clips
                self.state.packName = catalog.displayName ?? catalog.title
            }
        case .preview(let clip):
            run {
                let file = try await self.prepare(clip)
                let playback = file.deletingPathExtension().appendingPathExtension("m4a")
                let data = try Data(contentsOf: file)
                let converted = try await Self.convert(data)
                try Task.checkCancellation()
                try converted.write(to: playback, options: .atomic)
                self.player.load(sourceURL: file, playbackURL: playback, autoplay: true)
            }
        case .send(let clip):
            run {
                self.isSending = true
                defer { self.isSending = false }
                let file = try await self.prepare(clip)
                guard await self.send(file, clip) else { throw NitroSoundError.invalidResponse }
                guard !Task.isCancelled else { return }
                self.onSent()
            }
        case .stop:
            task?.cancel()
            task = nil
            player.reset()
            if !isSending {
                removeFiles()
            }
            state.busy = false
        }
    }
    
    private func run(_ operation: @escaping () async throws -> Void) {
        guard !state.busy else { return }
        player.reset()
        removeFiles()
        state.busy = true
        state.failed = false
        task = Task { [weak self] in
            do {
                try await operation()
            } catch {
                if !Task.isCancelled {
                    self?.state.failed = true
                }
            }
            if Task.isCancelled {
                self?.removeFiles()
            }
            if !Task.isCancelled {
                self?.state.busy = false
            }
        }
    }
    
    private func prepare(_ clip: NitroSoundClip) async throws -> URL {
        let data = try await service.download(clip)
        try Task.checkCancellation()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        self.directory = directory
        let file = directory.appendingPathComponent("sound.ogg")
        try data.write(to: file, options: .atomic)
        return file
    }
    
    @concurrent private static func convert(_ data: Data) async throws -> Data {
        try Task.checkCancellation()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("preview.ogg")
        let playback = directory.appendingPathComponent("preview.m4a")
        try data.write(to: file)
        try AudioConverter().convertToMPEG4AAC(sourceURL: file, destinationURL: playback)
        return try Data(contentsOf: playback)
    }
    
    private func removeFiles() {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        directory = nil
    }
}

struct NitroSoundPicker: View {
    @Bindable var context: NitroSoundPickerViewModel.Context
    let onCancel: () -> Void
    
    var body: some View {
        ElementNavigationStack {
            List {
                if context.viewState.failed {
                    Text(UntranslatedL10n.screenNitroSoundsErrorIos)
                        .foregroundStyle(.compound.textCriticalPrimary)
                    if context.viewState.clips.isEmpty {
                        Button(L10n.actionRetry) { context.send(viewAction: .load) }
                    }
                }
                ForEach(context.viewState.clips.filter { context.query.isEmpty || $0.title.localizedCaseInsensitiveContains(context.query) || context.viewState.packName.localizedCaseInsensitiveContains(context.query) }) { clip in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(clip.title)
                            Text(context.viewState.packName).font(.compound.bodySM)
                        }
                        Spacer()
                        Button { context.send(viewAction: .preview(clip)) } label: { CompoundIcon(\.playSolid) }
                            .accessibilityLabel(UntranslatedL10n.screenNitroSoundsPreviewIos)
                        Button(L10n.actionSend) { context.send(viewAction: .send(clip)) }
                    }
                    .buttonStyle(.borderless)
                    .disabled(context.viewState.busy)
                }
            }
            .compoundList()
            .searchable(text: $context.query)
            .navigationTitle(UntranslatedL10n.screenNitroSoundsTitleIos)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.actionCancel, action: onCancel)
                }
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 12) {
                        ZStack {
                            if context.viewState.busy {
                                ProgressView()
                            }
                        }
                        .frame(width: 20, height: 20)
                        .accessibilityHidden(!context.viewState.busy)
                        Button(L10n.actionStop) { context.send(viewAction: .stop) }.disabled(context.viewState.busy)
                    }
                }
            }
        }
    }
}

struct NitroSoundPicker_Previews: PreviewProvider {
    static let models = [
        NitroSoundPickerState(),
        NitroSoundPickerState(busy: true),
        NitroSoundPickerState(failed: true),
        NitroSoundPickerState(clips: [.init(id: "sample", title: "Sample sound", url: NitroSoundService.catalogURL,
                                            duration: 1000, size: 3, sha256: "", waveform: [])], packName: "Lakatoš"),
        NitroSoundPickerState(clips: [.init(id: "sample", title: "Sample sound", url: NitroSoundService.catalogURL,
                                            duration: 1000, size: 3, sha256: "", waveform: [])], busy: true, packName: "Lakatoš")
    ].map { NitroSoundPickerViewModel(send: { _, _ in false }, onSent: { }, initialState: $0) }
    
    static var previews: some View {
        ForEach(models.indices, id: \.self) { index in
            NitroSoundPicker(context: models[index].context) { }
        }
    }
}
