import MarstekCore
import Testing

@Test func chargingUsesESPowerAndValidBatteryCapacity() {
    let es = ESStatusResult(batSoc: FlexibleDouble(75), pvPower: FlexibleDouble(120), ongridPower: FlexibleDouble(-2050),
                            offgridPower: FlexibleDouble(-8), batPower: FlexibleDouble(2000))
    let battery = BatStatusResult(soc: FlexibleDouble(70), batTemp: FlexibleDouble(274),
                                  batCapacity: FlexibleDouble(3840), ratedCapacity: FlexibleDouble(5120))
    let sample = PowerMetricsNormalizer.normalize(es: es, bat: battery, mode: nil, wifi: nil, settings: AppSettings())
    #expect(sample.soc == 75)
    #expect(sample.batTempC == 27.4)
    #expect(sample.remainingWh == 3840)
    #expect(sample.netBatteryW == 2000)
    #expect(sample.chargingW == 2170)
    #expect(sample.backupLoadW == 0)
    #expect(sample.flowState == .charging)
    #expect(sample.estimatedTime(reserveSocPercent: 12) == "Full in 38m")
}

@Test func suspiciousBatteryPowerFallsBackAndClampsSOC() {
    let es = ESStatusResult(batSoc: FlexibleDouble(114), batCap: FlexibleDouble(5120),
                            ongridPower: FlexibleDouble(340), batPower: FlexibleDouble(0))
    let bat = BatStatusResult(batCapacity: FlexibleDouble(500), ratedCapacity: FlexibleDouble(-1))
    let reading = PowerMetricsNormalizer.normalize(es: es, bat: bat, mode: nil, wifi: nil,
                                                   settings: AppSettings(invertBatteryPower: true))
    #expect(reading.soc == 100)
    #expect(reading.remainingWh == 5120)
    #expect(reading.netBatteryW == -340)
    #expect(reading.gridDischargingW == 340)
    #expect(reading.flowState == .discharging)
    #expect(reading.estimatedTime(reserveSocPercent: 12) == "~13h 15m left")
}

@Test func backupPowerDistinguishesBypassFromDischarge() {
    let es = ESStatusResult(batSoc: FlexibleDouble(100), offgridPower: FlexibleDouble(220))
    let bypass = PowerMetricsNormalizer.normalize(es: es, bat: BatStatusResult(chargFlag: false), mode: nil,
                                                 wifi: nil, settings: AppSettings())
    let outage = PowerMetricsNormalizer.normalize(es: es, bat: nil, mode: nil, wifi: nil, settings: AppSettings())
    #expect(bypass.netBatteryW == 0)
    #expect(bypass.flowState == .upsBypass)
    #expect(bypass.estimatedTime(reserveSocPercent: 12) == nil)
    #expect(outage.netBatteryW == -220)
    #expect(outage.flowState == .discharging)
}

@Test func validBatteryPowerCanBeInvertedAndETACaps() {
    let es = ESStatusResult(batSoc: FlexibleDouble(0), batPower: FlexibleDouble(-25))
    let sample = PowerMetricsNormalizer.normalize(es: es, bat: nil, mode: nil, wifi: nil,
                                                  settings: AppSettings(invertBatteryPower: true))
    #expect(sample.netBatteryW == 25)
    #expect(sample.ratedWh == 5120)
    #expect(sample.estimatedTime(reserveSocPercent: 12) == ">99h")
}
