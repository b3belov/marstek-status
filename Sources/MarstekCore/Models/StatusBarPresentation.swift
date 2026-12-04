public struct StatusBarPresentation: Sendable, Equatable {
    public let showsBatteryIcon: Bool
    public let usesFallbackIcon: Bool
    public let text: String
    public let accessibilityLabel: String

    public static func build(sample: TelemetrySample?, settings: AppSettings, isConfigured: Bool) -> Self {
        let showsBatteryIcon = settings.statusBarBatteryStyle == .icon
        let showsBatteryText = settings.statusBarBatteryStyle == .text

        guard isConfigured else {
            return Self(showsBatteryIcon: showsBatteryIcon, usesFallbackIcon: false,
                        text: "Setup", accessibilityLabel: "Marstek Status, setup")
        }
        guard let sample else {
            return Self(showsBatteryIcon: showsBatteryIcon, usesFallbackIcon: false,
                        text: showsBatteryText ? "--% Offline" : "Offline", accessibilityLabel: "Marstek Status, offline")
        }

        let percent = Int(sample.soc.rounded())
        var accessibilityLabel = "Marstek Status, \(percent) percent"
        var parts: [String] = []
        if showsBatteryText {
            parts.append("\(percent)%")
        }
        if settings.showPowerInStatusBar {
            let power = EnergyCalculator.formatPower(watts: sample.netBatteryW, alwaysWatts: settings.alwaysShowWattsInStatusBar)
            parts.append(power)
            accessibilityLabel += ", \(power)"
        }
        if settings.showBatteryTempInStatusBar, let temp = sample.batTempC {
            let degrees = Int(temp.rounded())
            parts.append("\(degrees)°C")
            accessibilityLabel += ", \(degrees) degrees Celsius"
        }

        let text = parts.joined(separator: " ")
        return Self(showsBatteryIcon: showsBatteryIcon, usesFallbackIcon: !showsBatteryIcon && text.isEmpty,
                    text: text, accessibilityLabel: accessibilityLabel)
    }
}
