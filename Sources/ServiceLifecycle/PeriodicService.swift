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

import AsyncAlgorithms
import Logging

/// A service that runs an asynchronous throwing closure on a fixed interval.
///
/// The first tick fires one interval after ``run()`` starts. If a tick throws, the error is logged
/// and the closure runs again on the next tick. If the closure runs longer than the interval, the
/// missed ticks run back to back until the schedule catches up. On graceful shutdown, the current
/// tick finishes and ``run()`` returns.
///
/// ```swift
/// let service = PeriodicService(interval: .seconds(60)) {
///     try await refreshCache()
/// }
/// ```
///
/// To fail fast during setup, use ``init(runningOnceThenEvery:logger:_:)``. It runs the closure
/// once before returning and rethrows the error if that run fails.
@available(macOS 13.0, iOS 16.0, watchOS 9.0, tvOS 16.0, *)
public struct PeriodicService: Service {
    private let interval: Duration
    private let logger: Logger
    private let body: @Sendable () async throws -> Void

    /// Creates a periodic service.
    ///
    /// - Parameters:
    ///   - interval: The time between ticks. Must be greater than zero.
    ///   - logger: The logger used to report failed ticks.
    ///   - body: The closure to run on every tick.
    public init(
        interval: Duration,
        logger: Logger = .current,
        _ body: @escaping @Sendable () async throws -> Void
    ) {
        precondition(interval > .zero, "The interval must be greater than zero")
        self.interval = interval
        self.logger = logger
        self.body = body
    }

    /// Creates a periodic service after running its closure once.
    ///
    /// The next run happens one interval after ``run()`` starts.
    ///
    /// - Parameters:
    ///   - interval: The time between ticks. Must be greater than zero.
    ///   - logger: The logger used to report failed ticks.
    ///   - body: The closure to run now and on every tick.
    /// - Throws: The error thrown by the first run of `body`.
    public init(
        runningOnceThenEvery interval: Duration,
        logger: Logger = .current,
        _ body: @escaping @Sendable () async throws -> Void
    ) async throws {
        self.init(interval: interval, logger: logger, body)
        try await body()
    }

    /// Runs the closure on every tick until graceful shutdown or cancellation.
    public func run() async throws {
        for await _ in AsyncTimerSequence(interval: self.interval, clock: .continuous).cancelOnGracefulShutdown() {
            if Task.isCancelled || Task.isShuttingDownGracefully { return }
            do {
                try await self.body()
            } catch {
                self.logger.debug(
                    "Periodic service tick failed, will retry on next tick",
                    metadata: ["sl-error": "\(error)"]
                )
            }
        }
    }
}
