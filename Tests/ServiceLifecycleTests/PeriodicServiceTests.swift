//===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftServiceLifecycle open source project
//
// Copyright (c) 2026 Apple Inc. and the SwiftServiceLifecycle project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftServiceLifecycle project authors
//
// SPDX-License-Identifier: Apache-2.0
//
//===----------------------------------------------------------------------===//

import ServiceLifecycle
import ServiceLifecycleTestKit
import Testing

struct PeriodicServiceTests {
    private struct TestError: Error {}

    private actor Recorder {
        var ticks = 0
        var finishedTick = false
        var sawCancellation = false

        @discardableResult
        func tick() -> Int {
            self.ticks += 1
            return self.ticks
        }

        func finishTick() { self.finishedTick = true }
        func cancelled() { self.sawCancellation = true }
    }

    @Test
    @available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *)
    func runRetriesAfterFailedTicks() async throws {
        let recorder = Recorder()
        try await testGracefulShutdown { trigger in
            let service = PeriodicService(interval: .milliseconds(1)) {
                if await recorder.tick() == 3 {
                    trigger.triggerGracefulShutdown()
                }
                throw TestError()
            }
            try await service.run()
        }
        #expect(await recorder.ticks == 3)
    }

    @Test(.timeLimit(.minutes(1)))
    @available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *)
    func gracefulShutdownLetsCurrentTickFinish() async throws {
        let recorder = Recorder()
        try await testGracefulShutdown { trigger in
            let service = PeriodicService(interval: .milliseconds(1)) {
                guard await recorder.tick() == 1 else { return }
                trigger.triggerGracefulShutdown()
                try await Task.sleep(for: .milliseconds(50))
                await recorder.finishTick()
            }
            try await service.run()
        }
        #expect(await recorder.finishedTick)
        #expect(await recorder.ticks == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    @available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *)
    func cancellationReachesCurrentTick() async throws {
        let recorder = Recorder()
        let task = Task {
            let service = PeriodicService(interval: .milliseconds(1)) {
                await recorder.tick()
                do {
                    try await Task.sleep(for: .seconds(60))
                } catch {
                    await recorder.cancelled()
                    throw error
                }
            }
            try await service.run()
        }
        while await recorder.ticks == 0 {
            await Task.yield()
        }
        task.cancel()
        try await task.value
        #expect(await recorder.sawCancellation)
        #expect(await recorder.ticks == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    @available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *)
    func gracefulShutdownWhileWaitingSkipsTicks() async throws {
        let recorder = Recorder()
        try await testGracefulShutdown { trigger in
            let service = PeriodicService(interval: .seconds(60)) {
                await recorder.tick()
            }
            trigger.triggerGracefulShutdown()
            try await service.run()
        }
        #expect(await recorder.ticks == 0)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *)
    func runningOnceInitRunsBodyBeforeReturning() async throws {
        let recorder = Recorder()
        try await testGracefulShutdown { trigger in
            let service = try await PeriodicService(runningOnceThenEvery: .milliseconds(1)) {
                if await recorder.tick() == 3 {
                    trigger.triggerGracefulShutdown()
                }
            }
            #expect(await recorder.ticks == 1)
            try await service.run()
        }
        #expect(await recorder.ticks == 3)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *)
    func runningOnceInitRethrowsFirstFailure() async {
        await #expect(throws: TestError.self) {
            try await PeriodicService(runningOnceThenEvery: .seconds(60)) {
                throw TestError()
            }
        }
    }
}
