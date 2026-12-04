import Foundation
import MarstekCore
import Testing

private func sample(_ seconds: TimeInterval, gridW: Double = 0, backupW: Double = 0, input: Double? = nil,
                    output: Double? = nil, load: Double? = nil) -> TelemetrySample {
    let es = ESStatusResult(ongridPower: FlexibleDouble(gridW), offgridPower: FlexibleDouble(backupW),
                            totalGridOutputEnergy: output.map(FlexibleDouble.init),
                            totalGridInputEnergy: input.map(FlexibleDouble.init), totalLoadEnergy: load.map(FlexibleDouble.init))
    return PowerMetricsNormalizer.normalize(es: es, bat: nil, mode: nil, wifi: nil, settings: AppSettings(),
                                            timestamp: Date(timeIntervalSince1970: seconds))
}

@Test func counterTotalsSurviveResetsAndUnsortedSamples() {
    let a = sample(0, gridW: -600, backupW: 120, input: 200, output: 50, load: 400)
    let b = sample(60, gridW: -600, backupW: 120, input: 240, output: 52, load: 409)
    let c = sample(120, gridW: -600, backupW: 120, input: 5, output: 53, load: 10)
    let missingCounter = sample(150, gridW: -600, backupW: 120)
    let d = sample(180, gridW: -600, backupW: 120, input: 20, output: 70, load: 30)
    let summary = EnergyCalculator.summarize([d, a, c, b, missingCounter])
    #expect(summary.chargedWh == 55)
    #expect(summary.dischargedWh == 20)
    #expect(summary.backupWh == 29)
}

@Test func quantizedCounterDoesNotDoubleCountIntegratedPower() {
    let summary = EnergyCalculator.summarize([
        sample(0, gridW: -200, input: 1000),
        sample(15, gridW: -200, input: 1000),
        sample(30, gridW: -200, input: 1000),
        sample(45, gridW: -200, input: 1001)
    ])
    #expect(summary.chargedWh == 1.0)
}

@Test func flatZeroCountersFallBackToIntegratedPower() {
    let summary = EnergyCalculator.summarize([
        sample(0, gridW: -200, backupW: 120, input: 0, output: 0, load: 0),
        sample(180, gridW: 400, backupW: 280, input: 0, output: 0, load: 0)
    ])
    #expect(summary.chargedWh == 5)
    #expect(summary.dischargedWh == 10)
    #expect(summary.backupWh == 10)
}

@Test func fallbackIntegratesMetricsIndependentlyAndSkipsLongGaps() {
    let a = sample(0, gridW: -600, backupW: 120, input: 100, output: 50, load: 200)
    let b = sample(300, gridW: 600, backupW: 240, input: 100, output: 70)
    let c = sample(1000, gridW: 600, backupW: 240, input: 100, output: 70)
    let summary = EnergyCalculator.summarize([a, b, c])
    #expect(summary.chargedWh == 25)
    #expect(summary.dischargedWh == 20)
    #expect(summary.backupWh == 15)
}

@Test func energyAndSignedPowerFormatting() {
    #expect(EnergyCalculator.formatEnergy(wh: 2180) == "2.18 kWh")
    #expect(EnergyCalculator.formatEnergy(wh: 450) == "450 Wh")
    #expect(EnergyCalculator.formatEnergy(wh: 0) == "0 Wh")
    #expect(EnergyCalculator.formatPower(watts: 2100) == "+2.1kW")
    #expect(EnergyCalculator.formatPower(watts: 2100, alwaysWatts: true) == "+2100W")
    #expect(EnergyCalculator.formatPower(watts: -340) == "-340W")
    #expect(EnergyCalculator.formatPower(watts: 0) == "0W")
}
