public struct StatusBarMetric: Sendable, Equatable {
    public let label: String
    public let value: String

    public init(label: String, value: String) {
        self.label = label
        self.value = value
    }
}

public struct StatusBarPresentation: Sendable, Equatable {
    public let showsBatteryIcon: Bool
    public let usesFallbackIcon: Bool
    public let metrics: [StatusBarMetric]
    public let text: String
    public let accessibilityLabel: String

    public static func build(sample: TelemetrySample?, settings: AppSettings, isConfigured: Bool) -> Self {
        let showsBatteryIcon = settings.statusBarBatteryStyle == .icon
        let showsBatteryText = settings.statusBarBatteryStyle == .text

        guard isConfigured else {
            return Self(showsBatteryIcon: showsBatteryIcon, usesFallbackIcon: false, metrics: [],
                        text: "Setup", accessibilityLabel: "Marstek Status, setup")
        }
        guard let sample else {
            return Self(showsBatteryIcon: showsBatteryIcon, usesFallbackIcon: false, metrics: [],
                        text: showsBatteryText ? "--% Offline" : "Offline", accessibilityLabel: "Marstek Status, offline")
        }

        let percent = Int(sample.soc.rounded())
        var accessibilityLabel = "Marstek Status, \(percent) percent"
        var metrics: [StatusBarMetric] = []
        if showsBatteryText {
            metrics.append(StatusBarMetric(label: "BAT", value: "\(percent)%"))
        }
        if settings.showPowerInStatusBar {
            let power = EnergyCalculator.formatPower(watts: sample.netBatteryW, alwaysWatts: settings.alwaysShowWattsInStatusBar)
            metrics.append(StatusBarMetric(label: "PWR", value: power))
            accessibilityLabel += ", \(power)"
        }
        if settings.showBatteryTempInStatusBar, let temp = sample.batTempC {
            let degrees = Int(temp.rounded())
            metrics.append(StatusBarMetric(label: "TEMP", value: "\(degrees)°C"))
            accessibilityLabel += ", \(degrees) degrees Celsius"
        }

        let text = metrics.map(\.value).joined(separator: " ")
        return Self(showsBatteryIcon: showsBatteryIcon, usesFallbackIcon: !showsBatteryIcon && text.isEmpty,
                    metrics: metrics, text: text, accessibilityLabel: accessibilityLabel)
    }
}
