import MarstekCore
import Testing

@Test func connectionStaysOnlineUntilThirdConsecutiveFailure() {
    var tracker = ConnectionHealthTracker()
    tracker.recordSuccess()

    for count in 1...2 {
        let message = "Timeout \(count)"
        tracker.recordFailure(message, hasSample: true, isFatal: false)
        #expect(tracker.consecutiveFailures == count)
        #expect(tracker.isOnline)
        #expect(tracker.transientError == message)
        #expect(tracker.offlineError == nil)
    }

    tracker.recordFailure("Timeout 3", hasSample: true, isFatal: false)
    #expect(tracker.consecutiveFailures == 3)
    #expect(!tracker.isOnline)
    #expect(tracker.offlineError == "Timeout 3")
    #expect(tracker.transientError == nil)
}

@Test(arguments: [1, 3]) func successfulPollClearsFailureState(failureCount: Int) {
    var tracker = ConnectionHealthTracker()
    tracker.recordSuccess()
    for _ in 0..<failureCount {
        tracker.recordFailure("Timeout", hasSample: true, isFatal: false)
    }

    tracker.recordSuccess()
    #expect(tracker.consecutiveFailures == 0)
    #expect(tracker.isOnline)
    #expect(tracker.offlineError == nil)
    #expect(tracker.transientError == nil)
}

@Test func firstFailureWithoutSampleIsOffline() {
    var tracker = ConnectionHealthTracker()
    tracker.recordFailure("Timeout", hasSample: false, isFatal: false)

    #expect(tracker.consecutiveFailures == 1)
    #expect(!tracker.isOnline)
    #expect(tracker.offlineError == "Timeout")
    #expect(tracker.transientError == nil)
}

@Test func firstFatalFailureIsOfflineEvenWithSample() {
    var tracker = ConnectionHealthTracker()
    tracker.recordSuccess()
    tracker.recordFailure("Invalid address", hasSample: true, isFatal: true)

    #expect(tracker.consecutiveFailures == 1)
    #expect(!tracker.isOnline)
    #expect(tracker.offlineError == "Invalid address")
    #expect(tracker.transientError == nil)
}

@Test func firstTickFetchesAllDetails() {
    let plan = PollScheduler.plan(tick: 1, forceDetails: false, hasES: true, hasBat: true, hasMode: true,
                                  hasWifi: true, detailRetryCount: 0)

    #expect(plan.fetchBat)
    #expect(plan.fetchMode)
    #expect(plan.fetchWifi)
    #expect(!plan.usedDetailRetry)
}

@Test func normalPollsStaggerSecondaryRequests() {
    var batteryTicks: [Int] = []
    var modeTicks: [Int] = []
    var wifiTicks: [Int] = []
    for tick in 2...60 {
        let plan = PollScheduler.plan(tick: tick, forceDetails: false, hasES: true, hasBat: true, hasMode: true,
                                      hasWifi: true, detailRetryCount: 0)
        if plan.fetchBat { batteryTicks.append(tick) }
        if plan.fetchMode { modeTicks.append(tick) }
        if plan.fetchWifi { wifiTicks.append(tick) }
        let secondaryCount = [plan.fetchBat, plan.fetchMode, plan.fetchWifi].filter { $0 }.count
        #expect(secondaryCount <= 1, "Tick \(tick)")
        #expect(!plan.usedDetailRetry)
    }

    #expect(batteryTicks == [2, 6, 14, 18, 22, 26, 34, 38, 42, 46, 54, 58])
    #expect(modeTicks == Array(stride(from: 4, through: 60, by: 4)))
    #expect(wifiTicks == [10, 30, 50])
}

@Test(arguments: 0...4) func missingDetailsRetryOneAtATime(retryCount: Int) {
    let batteryPlan = PollScheduler.plan(tick: 10, forceDetails: false, hasES: true, hasBat: false, hasMode: false,
                                         hasWifi: true, detailRetryCount: retryCount)
    let modePlan = PollScheduler.plan(tick: 10, forceDetails: false, hasES: true, hasBat: true, hasMode: false,
                                      hasWifi: true, detailRetryCount: retryCount)
    let expectsRetry = retryCount < 3

    #expect(batteryPlan.usedDetailRetry == expectsRetry)
    #expect(batteryPlan.fetchBat == expectsRetry)
    #expect(!batteryPlan.fetchMode)
    #expect(batteryPlan.fetchWifi == !expectsRetry)

    #expect(modePlan.usedDetailRetry == expectsRetry)
    #expect(!modePlan.fetchBat)
    #expect(modePlan.fetchMode == expectsRetry)
    #expect(modePlan.fetchWifi == !expectsRetry)
}
