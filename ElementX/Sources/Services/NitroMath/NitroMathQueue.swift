//
// Copyright 2026 Nitrovery Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

/// Serializes rendering while retaining only requests that still have consumers.
@Observable
final class NitroMathQueue {
    private struct Job {
        var waiters: [UUID: CheckedContinuation<NitroMathRenderer.Rendered?, Never>]
        let render: () async -> NitroMathRenderer.Rendered?
    }
    
    private var jobs = [String: Job]()
    private var order = [String]()
    private var running: String?
    private var worker: Task<Void, Never>?
    var pendingCount: Int {
        jobs.count
    }
    
    var consumerCount: Int {
        jobs.values.reduce(0) { $0 + $1.waiters.count }
    }
    
    var isRendering: Bool {
        running != nil
    }
    
    func request(key: String, render: @escaping () async -> NitroMathRenderer.Rendered?) async -> NitroMathRenderer.Rendered? {
        guard !Task.isCancelled else { return nil }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { continuation.resume(returning: nil); return }
                if jobs[key] == nil {
                    jobs[key] = Job(waiters: [:], render: render)
                    order.append(key)
                }
                jobs[key]?.waiters[waiterID] = continuation
                if worker == nil {
                    worker = Task { await self.drain() }
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(key: key, waiterID: waiterID) }
        }
    }
    
    private func cancel(key: String, waiterID: UUID) {
        jobs[key]?.waiters.removeValue(forKey: waiterID)?.resume(returning: nil)
        if jobs[key]?.waiters.isEmpty == true, running != key {
            jobs[key] = nil
            order.removeAll { $0 == key }
        }
    }
    
    private func drain() async {
        while !order.isEmpty {
            let key = order.removeFirst()
            guard let job = jobs[key] else { continue }
            running = key
            let result = await job.render()
            let waiters = jobs.removeValue(forKey: key)?.waiters ?? [:]
            running = nil
            for waiter in waiters.values {
                waiter.resume(returning: result)
            }
        }
        worker = nil
    }
}
