import Foundation
import MarstekCore
import Testing

private let settingsKey = "MarstekStatus.settings"

private func withSettingsDefaults(_ check: (UserDefaults) throws -> Void) throws {
    let suite = "MarstekStatus.AppSettingsTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try check(defaults)
}

@Test func settingsRoundTripTrimsText() throws {
    try withSettingsDefaults { defaults in
        let original = AppSettings(deviceIP: " \tvenus.local\n", udpPort: 31000, pollIntervalSeconds: 30,
                                   invertBatteryPower: true, alwaysShowWattsInStatusBar: true, reserveSocPercent: 42,
                                   demoModeEnabled: true, customDeviceName: " Garage battery \n",
                                   statusBarBatteryStyle: .text, showBatteryTempInStatusBar: true, showPowerInStatusBar: false)
        var expected = original
        expected.deviceIP = "venus.local"
        expected.customDeviceName = "Garage battery"

        original.save(to: defaults)
        let encoded = try #require(defaults.data(forKey: settingsKey))
        #expect(try JSONDecoder().decode(AppSettings.self, from: encoded) == expected)
        #expect(AppSettings.load(from: defaults) == expected)

        defaults.set(try JSONEncoder().encode(original), forKey: settingsKey)
        #expect(AppSettings.load(from: defaults) == expected)
    }
}

@Test func legacySettingsKeepConnectionAndDefaultStatusBarOptions() throws {
    let data = Data("""
        {
            "deviceIP": "192.168.1.100",
            "udpPort": 31000,
            "pollIntervalSeconds": 15,
            "invertBatteryPower": false,
            "alwaysShowWattsInStatusBar": true,
            "reserveSocPercent": 12,
            "demoModeEnabled": false,
            "customDeviceName": "Garage battery"
        }
        """.utf8)
    let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
    #expect(decoded.deviceIP == "192.168.1.100")
    #expect(decoded.udpPort == 31000)
    #expect(decoded.statusBarBatteryStyle == .icon)
    #expect(!decoded.showBatteryTempInStatusBar)
    #expect(decoded.showPowerInStatusBar)

    try withSettingsDefaults { defaults in
        defaults.set(data, forKey: settingsKey)
        #expect(AppSettings.load(from: defaults) == decoded)
    }
}

@Test func settingsSanitizeInvalidValuesOnSaveAndLoad() throws {
    try withSettingsDefaults { defaults in
        let original = AppSettings(deviceIP: "venus.local", udpPort: 0, pollIntervalSeconds: 20, reserveSocPercent: -5)
        let expected = AppSettings(deviceIP: "venus.local", udpPort: 30000, pollIntervalSeconds: 15, reserveSocPercent: 0)
        original.save(to: defaults)
        let data = try #require(defaults.data(forKey: settingsKey))
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == expected)

        for invalidPort in [-1, 0, 65536] {
            var wireSettings = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            wireSettings["udpPort"] = invalidPort
            wireSettings["pollIntervalSeconds"] = -1
            wireSettings["reserveSocPercent"] = 75
            defaults.set(try JSONSerialization.data(withJSONObject: wireSettings), forKey: settingsKey)
            var upperBound = expected
            upperBound.reserveSocPercent = 50
            #expect(AppSettings.load(from: defaults) == upperBound)
        }
    }
}

@Test func portParsing() {
    #expect(AppSettings.parsePort(" \t30000\n") == 30000)
    #expect(AppSettings.parsePort("1") == 1)
    #expect(AppSettings.parsePort("65535") == 65535)
    for invalid in ["", " ", "0", "-1", "65536", "30 000", "30000.0", "port"] {
        #expect(AppSettings.parsePort(invalid) == nil)
    }
}

@Test func hostValidation() {
    for valid in ["", "192.168.1.100", "255.255.255.255", "localhost", "Venus-2.local", "battery.example.com."] {
        #expect(AppSettings.isValidHost(valid))
    }
    for invalid in [" ", " venus.local", "venus.local\n", "venus\u{0}.local", "venus\tlocal", "venus..local",
                    ".local", "-venus.local", "venus-.local", "venus_e.local", "256.1.1.1", "192.168.1",
                    "2001:db8::1", "venus.local:30000", "https://venus.local", String(repeating: "a", count: 64)] {
        #expect(!AppSettings.isValidHost(invalid))
    }
}
