import Foundation

public struct DailyEnergySummary: Sendable, Equatable {
    public let chargedWh: Double
    public let dischargedWh: Double
    public let backupWh: Double
}

public enum EnergyCalculator {
    public static func summarize(_ samples: [TelemetrySample]) -> DailyEnergySummary {
        let sorted = samples.sorted { $0.timestamp < $1.timestamp }
        return DailyEnergySummary(
            chargedWh: energy(sorted, counter: \.totalGridInputWh, power: \.chargingW),
            dischargedWh: energy(sorted, counter: \.totalGridOutputWh, power: \.gridDischargingW),
            backupWh: energy(sorted, counter: \.totalLoadWh, power: \.backupLoadW)
        )
    }

    private static func energy(_ samples: [TelemetrySample], counter: KeyPath<TelemetrySample, Double?>,
                               power: KeyPath<TelemetrySample, Double>) -> Double {
        var counterDelta = 0.0
        var previousCounter: Double?
        for sample in samples {
            guard let value = sample[keyPath: counter] else { continue }
            if let previousCounter, value >= previousCounter {
                counterDelta += value - previousCounter
            }
            previousCounter = value
        }
        if counterDelta > 0 { return counterDelta }

        var integratedWh = 0.0
        for (previous, current) in zip(samples, samples.dropFirst()) {
            let seconds = current.timestamp.timeIntervalSince(previous.timestamp)
            guard seconds > 0, seconds <= 600 else { continue }
            integratedWh += (previous[keyPath: power] + current[keyPath: power]) / 2 * (seconds / 3600)
        }
        return integratedWh
    }

    public static func formatEnergy(wh: Double) -> String {
        wh >= 1000 ? String(format: "%.2f kWh", wh / 1000) : String(format: "%.0f Wh", max(0, wh))
    }

    public static func formatPower(watts: Double, alwaysWatts: Bool = false) -> String {
        let magnitude = abs(watts)
        guard magnitude.isFinite, magnitude.rounded() > 0 else { return "0W" }
        let sign = watts < 0 ? "-" : "+"
        let formatted = !alwaysWatts && magnitude >= 1000
            ? String(format: "%.1fkW", (magnitude / 100).rounded() / 10)
            : String(format: "%.0fW", magnitude.rounded())
        return sign + formatted
    }
}
