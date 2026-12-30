import Darwin
import Foundation

public enum StatusBarBatteryStyle: String, Codable, Sendable, Equatable, CaseIterable {
    case icon, text, hidden
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var deviceIP: String
    public var udpPort: UInt16
    public var pollIntervalSeconds: Int
    public var invertBatteryPower: Bool
    public var alwaysShowWattsInStatusBar: Bool
    public var reserveSocPercent: Int
    public var customDeviceName: String
    public var statusBarBatteryStyle: StatusBarBatteryStyle
    public var showBatteryTempInStatusBar: Bool
    public var showPowerInStatusBar: Bool
    public var automaticDiscoveryEnabled: Bool
    public var discoveredDeviceMAC: String?
    public var notifyOnPowerFlowChange: Bool

    private static let defaultsKey = "MarstekStatus.settings"
    private static let defaultPort: UInt16 = 30000

    private enum CodingKeys: String, CodingKey {
        case deviceIP, udpPort, pollIntervalSeconds, invertBatteryPower
        case alwaysShowWattsInStatusBar, reserveSocPercent, customDeviceName
        case statusBarBatteryStyle, showBatteryTempInStatusBar, showPowerInStatusBar
        case automaticDiscoveryEnabled, discoveredDeviceMAC, notifyOnPowerFlowChange
    }

    public init(deviceIP: String = "", udpPort: UInt16 = 30000, pollIntervalSeconds: Int = 15,
                invertBatteryPower: Bool = false, alwaysShowWattsInStatusBar: Bool = false,
                reserveSocPercent: Int = 12, customDeviceName: String = "",
                statusBarBatteryStyle: StatusBarBatteryStyle = .icon, showBatteryTempInStatusBar: Bool = false,
                showPowerInStatusBar: Bool = true, automaticDiscoveryEnabled: Bool = false,
                discoveredDeviceMAC: String? = nil, notifyOnPowerFlowChange: Bool = false) {
        self.deviceIP = deviceIP
        self.udpPort = udpPort
        self.pollIntervalSeconds = pollIntervalSeconds
        self.invertBatteryPower = invertBatteryPower
        self.alwaysShowWattsInStatusBar = alwaysShowWattsInStatusBar
        self.reserveSocPercent = reserveSocPercent
        self.customDeviceName = customDeviceName
        self.statusBarBatteryStyle = statusBarBatteryStyle
        self.showBatteryTempInStatusBar = showBatteryTempInStatusBar
        self.showPowerInStatusBar = showPowerInStatusBar
        self.automaticDiscoveryEnabled = automaticDiscoveryEnabled
        self.discoveredDeviceMAC = discoveredDeviceMAC
        self.notifyOnPowerFlowChange = notifyOnPowerFlowChange
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let port = (try? values.decode(UInt16.self, forKey: .udpPort)) ?? Self.defaultPort
        self.init(
            deviceIP: try values.decode(String.self, forKey: .deviceIP),
            udpPort: port,
            pollIntervalSeconds: try values.decode(Int.self, forKey: .pollIntervalSeconds),
            invertBatteryPower: try values.decode(Bool.self, forKey: .invertBatteryPower),
            alwaysShowWattsInStatusBar: try values.decode(Bool.self, forKey: .alwaysShowWattsInStatusBar),
            reserveSocPercent: try values.decode(Int.self, forKey: .reserveSocPercent),
            customDeviceName: try values.decode(String.self, forKey: .customDeviceName),
            statusBarBatteryStyle: try values.decodeIfPresent(StatusBarBatteryStyle.self, forKey: .statusBarBatteryStyle) ?? .icon,
            showBatteryTempInStatusBar: try values.decodeIfPresent(Bool.self, forKey: .showBatteryTempInStatusBar) ?? false,
            showPowerInStatusBar: try values.decodeIfPresent(Bool.self, forKey: .showPowerInStatusBar) ?? true,
            automaticDiscoveryEnabled: try values.decodeIfPresent(Bool.self, forKey: .automaticDiscoveryEnabled) ?? false,
            discoveredDeviceMAC: try values.decodeIfPresent(String.self, forKey: .discoveredDeviceMAC),
            notifyOnPowerFlowChange: try values.decodeIfPresent(Bool.self, forKey: .notifyOnPowerFlowChange) ?? false
        )
    }

    public static func load(from defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey: defaultsKey),
              let settings = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return settings.sanitized
    }

    public func save(to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(sanitized) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    public static func parsePort(_ raw: String) -> UInt16? {
        guard let port = UInt16(raw.trimmingCharacters(in: .whitespacesAndNewlines)), port > 0 else { return nil }
        return port
    }

    public static func isValidHost(_ raw: String) -> Bool {
        if raw.isEmpty { return true }
        guard raw.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil else { return false }
        var address = in_addr()
        if inet_pton(AF_INET, raw, &address) == 1 { return true }

        let hostname = raw.hasSuffix(".") ? raw.dropLast() : raw[...]
        guard hostname.utf8.count <= 253 else { return false }
        // Prevent malformed dotted IPv4 literals from being interpreted as hostnames.
        if raw.contains("."), raw.wholeMatch(of: /[0-9.]+/) != nil { return false }
        return hostname.split(separator: ".", omittingEmptySubsequences: false).allSatisfy { label in
            label.wholeMatch(of: /[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?/) != nil
        }
    }

    private var sanitized: Self {
        var settings = self
        settings.deviceIP = deviceIP.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.customDeviceName = customDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if udpPort == 0 { settings.udpPort = Self.defaultPort }
        if ![10, 15, 30, 60].contains(pollIntervalSeconds) { settings.pollIntervalSeconds = 15 }
        settings.reserveSocPercent = min(50, max(0, reserveSocPercent))
        return settings
    }
}
