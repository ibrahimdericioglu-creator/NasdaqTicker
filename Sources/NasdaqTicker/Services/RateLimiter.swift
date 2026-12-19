import Foundation

public actor RateLimiter {
    public let maxPerMinuteCeiling: Int
    public let minPerMinuteFloor: Int
    public let maxPerSecond: Int

    private var dynamicLimitPerMinute: Int
    private var minuteTimestamps: [Date] = []
    private var secondTimestamps: [Date] = []
    private var cooldownUntil: Date?
    private var consecutiveSuccesses: Int = 0

    public init(
        maxPerMinuteCeiling: Int = 55,
        minPerMinuteFloor: Int = 20,
        maxPerSecond: Int = 5
    ) {
        let safeCeiling = max(1, min(maxPerMinuteCeiling, 55))
        let safeFloor = max(1, min(minPerMinuteFloor, safeCeiling))
        self.maxPerMinuteCeiling = safeCeiling
        self.minPerMinuteFloor = safeFloor
        self.maxPerSecond = max(1, min(maxPerSecond, 25))
        self.dynamicLimitPerMinute = safeCeiling
    }

    public func currentLimitPerMinute() -> Int {
        dynamicLimitPerMinute
    }

    public func acquire() async throws {
        while true {
            try Task.checkCancellation()
            let now = Date()

            if let until = cooldownUntil, until > now {
                let waitTime = min(until.timeIntervalSince(now), 65.0)
                let nanos = UInt64(max(0.05, waitTime + 0.05) * 1_000_000_000)
                try await Task.sleep(nanoseconds: nanos)
                continue
            }

            pruneExpired(relativeTo: now)

            if minuteTimestamps.count < dynamicLimitPerMinute && secondTimestamps.count < maxPerSecond {
                minuteTimestamps.append(now)
                secondTimestamps.append(now)
                return
            }

            var waitSeconds: TimeInterval = 0.05
            if minuteTimestamps.count >= dynamicLimitPerMinute, let oldestMinute = minuteTimestamps.first {
                let elapsed = now.timeIntervalSince(oldestMinute)
                waitSeconds = max(waitSeconds, (60.05 - elapsed))
            }
            if secondTimestamps.count >= maxPerSecond, let oldestSecond = secondTimestamps.first {
                let elapsed = now.timeIntervalSince(oldestSecond)
                waitSeconds = max(waitSeconds, (1.05 - elapsed))
            }

            let clampedWait = min(max(waitSeconds, 0.05), 60.5)
            try await Task.sleep(nanoseconds: UInt64(clampedWait * 1_000_000_000))
        }
    }

    public func recordRateLimitHit(cooldownSeconds: TimeInterval = 60.0) {
        let now = Date()
        let targetUntil = now.addingTimeInterval(cooldownSeconds)
        if let existing = cooldownUntil {
            cooldownUntil = max(existing, targetUntil)
        } else {
            cooldownUntil = targetUntil
        }
        consecutiveSuccesses = 0
        dynamicLimitPerMinute = max(minPerMinuteFloor, dynamicLimitPerMinute - 10)
    }

    public func recordSuccess() {
        consecutiveSuccesses += 1
        if consecutiveSuccesses >= 30 && dynamicLimitPerMinute < maxPerMinuteCeiling {
            dynamicLimitPerMinute = min(maxPerMinuteCeiling, dynamicLimitPerMinute + 5)
            consecutiveSuccesses = 0
        }
    }

    public func reset() {
        minuteTimestamps.removeAll()
        secondTimestamps.removeAll()
        cooldownUntil = nil
        consecutiveSuccesses = 0
        dynamicLimitPerMinute = maxPerMinuteCeiling
    }

    private func pruneExpired(relativeTo now: Date) {
        minuteTimestamps.removeAll { ts in
            let elapsed = now.timeIntervalSince(ts)
            return elapsed >= 60.0 || elapsed < 0
        }
        secondTimestamps.removeAll { ts in
            let elapsed = now.timeIntervalSince(ts)
            return elapsed >= 1.0 || elapsed < 0
        }
    }
}
