import MarstekCore
import Testing

private func telemetry(temperature: Double? = 22.6) -> TelemetrySample {
    PowerMetricsNormalizer.normalize(
        es: ESStatusResult(batSoc: FlexibleDouble(64.6), batPower: FlexibleDouble(-2100)),
        bat: BatStatusResult(batTemp: temperature.map { FlexibleDouble($0) }),
        mode: nil, wifi: nil, settings: AppSettings()
    )
}

@Test func statusBarBatteryIconWithPowerAndTemperature() {
    let settings = AppSettings(showBatteryTempInStatusBar: true)
    let presentation = StatusBarPresentation.build(sample: telemetry(), settings: settings, isConfigured: true)

    #expect(presentation.showsBatteryIcon)
    #expect(!presentation.usesFallbackIcon)
    #expect(presentation.text == "-2.1kW 23°C")
    #expect(presentation.accessibilityLabel == "Marstek Status, 65 percent, -2.1kW, 23 degrees Celsius")
}

@Test func statusBarBatteryTextWithPowerAndTemperature() {
    let settings = AppSettings(alwaysShowWattsInStatusBar: true, statusBarBatteryStyle: .text,
                               showBatteryTempInStatusBar: true)
    let presentation = StatusBarPresentation.build(sample: telemetry(), settings: settings, isConfigured: true)

    #expect(!presentation.showsBatteryIcon)
    #expect(!presentation.usesFallbackIcon)
    #expect(presentation.text == "65% -2100W 23°C")
    #expect(presentation.accessibilityLabel == "Marstek Status, 65 percent, -2100W, 23 degrees Celsius")
}

@Test func statusBarBatteryIconOnly() {
    let settings = AppSettings(showPowerInStatusBar: false)
    let presentation = StatusBarPresentation.build(sample: telemetry(), settings: settings, isConfigured: true)

    #expect(presentation.showsBatteryIcon)
    #expect(!presentation.usesFallbackIcon)
    #expect(presentation.text.isEmpty)
    #expect(presentation.accessibilityLabel == "Marstek Status, 65 percent")
}

@Test func statusBarPowerOnly() {
    let settings = AppSettings(statusBarBatteryStyle: .hidden)
    let presentation = StatusBarPresentation.build(sample: telemetry(), settings: settings, isConfigured: true)

    #expect(!presentation.showsBatteryIcon)
    #expect(!presentation.usesFallbackIcon)
    #expect(presentation.text == "-2.1kW")
    #expect(presentation.accessibilityLabel == "Marstek Status, 65 percent, -2.1kW")
}

@Test func statusBarTemperatureOnly() {
    let settings = AppSettings(statusBarBatteryStyle: .hidden, showBatteryTempInStatusBar: true, showPowerInStatusBar: false)
    let presentation = StatusBarPresentation.build(sample: telemetry(), settings: settings, isConfigured: true)

    #expect(!presentation.showsBatteryIcon)
    #expect(!presentation.usesFallbackIcon)
    #expect(presentation.text == "23°C")
    #expect(presentation.accessibilityLabel == "Marstek Status, 65 percent, 23 degrees Celsius")
}

@Test(arguments: [false, true])
func statusBarFallbackWhenNoConfiguredContentIsAvailable(showTemperature: Bool) {
    let settings = AppSettings(statusBarBatteryStyle: .hidden, showBatteryTempInStatusBar: showTemperature,
                               showPowerInStatusBar: false)
    let sample = telemetry(temperature: showTemperature ? nil : 22.6)
    let presentation = StatusBarPresentation.build(sample: sample, settings: settings, isConfigured: true)

    #expect(!presentation.showsBatteryIcon)
    #expect(presentation.usesFallbackIcon)
    #expect(presentation.text.isEmpty)
    #expect(presentation.accessibilityLabel == "Marstek Status, 65 percent")
}

@Test(arguments: StatusBarBatteryStyle.allCases)
func statusBarSetup(style: StatusBarBatteryStyle) {
    let settings = AppSettings(statusBarBatteryStyle: style)
    let presentation = StatusBarPresentation.build(sample: telemetry(), settings: settings, isConfigured: false)

    #expect(presentation.showsBatteryIcon == (style == .icon))
    #expect(!presentation.usesFallbackIcon)
    #expect(presentation.text == "Setup")
    #expect(presentation.accessibilityLabel == "Marstek Status, setup")
}

@Test(arguments: StatusBarBatteryStyle.allCases)
func statusBarOffline(style: StatusBarBatteryStyle) {
    let settings = AppSettings(statusBarBatteryStyle: style)
    let presentation = StatusBarPresentation.build(sample: nil, settings: settings, isConfigured: true)

    #expect(presentation.showsBatteryIcon == (style == .icon))
    #expect(!presentation.usesFallbackIcon)
    #expect(presentation.text == (style == .text ? "--% Offline" : "Offline"))
    #expect(presentation.accessibilityLabel == "Marstek Status, offline")
}
