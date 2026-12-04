public struct ConnectionHealthTracker: Sendable, Equatable {
    public let offlineThreshold: Int
    public private(set) var consecutiveFailures = 0
    public private(set) var isOnline = false
    public private(set) var offlineError: String?
    public private(set) var transientError: String?

    public init(offlineThreshold: Int = 3) {
        self.offlineThreshold = offlineThreshold
    }

    public mutating func reset() {
        self = ConnectionHealthTracker(offlineThreshold: offlineThreshold)
    }

    public mutating func recordSuccess() {
        consecutiveFailures = 0
        isOnline = true
        offlineError = nil
        transientError = nil
    }

    public mutating func recordFailure(_ message: String, hasSample: Bool, isFatal: Bool) {
        consecutiveFailures += 1
        if hasSample && !isFatal && consecutiveFailures < offlineThreshold {
            isOnline = true
            transientError = message
            offlineError = nil
        } else {
            isOnline = false
            offlineError = message
            transientError = nil
        }
    }
}

public struct PollPlan: Sendable, Equatable {
    public let fetchBat: Bool
    public let fetchMode: Bool
    public let fetchWifi: Bool
    public let usedDetailRetry: Bool
}

public enum PollScheduler {
    public static func plan(tick: Int, forceDetails: Bool, hasES: Bool, hasBat: Bool, hasMode: Bool,
                            hasWifi: Bool, detailRetryCount: Int) -> PollPlan {
        if tick == 1 || forceDetails || !hasES {
            return PollPlan(fetchBat: true, fetchMode: true,
                            fetchWifi: tick == 1 || !hasWifi || tick.isMultiple(of: 20), usedDetailRetry: false)
        }
        if !hasBat && detailRetryCount < 3 {
            return PollPlan(fetchBat: true, fetchMode: false, fetchWifi: false, usedDetailRetry: true)
        }
        if !hasMode && detailRetryCount < 3 {
            return PollPlan(fetchBat: false, fetchMode: true, fetchWifi: false, usedDetailRetry: true)
        }
        let fetchWifi = tick % 20 == 10
        let fetchBat = !fetchWifi && tick % 4 == 2
        let fetchMode = !fetchWifi && tick % 4 == 0
        return PollPlan(fetchBat: fetchBat, fetchMode: fetchMode, fetchWifi: fetchWifi, usedDetailRetry: false)
    }
}
