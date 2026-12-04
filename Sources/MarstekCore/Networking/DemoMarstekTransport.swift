import Foundation

public actor DemoMarstekTransport: MarstekTransport {
    private static let device = MarstekDeviceInfo(device: "Marstek Venus E", ver: 150, bleMac: "DEMO00000001",
                                                  wifiName: "Marstek Demo", ip: "192.0.2.10", src: "venus-e-demo")
    private var liveFrame = DemoMarstekTransport.frame(at: Date())
    private var tick = 0

    public init() {}

    public func discoverDevices(port: UInt16, timeout: TimeInterval) async throws -> [MarstekDeviceInfo] {
        [Self.device]
    }

    public func getDevice(ip: String, port: UInt16) async throws -> (MarstekDeviceInfo, String) {
        (Self.device, try Self.response(Self.device))
    }

    public func getESStatus(ip: String, port: UInt16) async throws -> (ESStatusResult, String) {
        tick = (tick + 1) % 120
        liveFrame = Self.frame(at: Date(), variation: sin(Double(tick) * .pi / 60))
        return (liveFrame.es, try Self.response(liveFrame.es))
    }

    public func getBatStatus(ip: String, port: UInt16) async throws -> (BatStatusResult, String) {
        (liveFrame.bat, try Self.response(liveFrame.bat))
    }

    public func getESMode(ip: String, port: UInt16) async throws -> (ESModeResult, String) {
        (liveFrame.mode, try Self.response(liveFrame.mode))
    }

    public func getWifiStatus(ip: String, port: UInt16) async throws -> (WifiStatusResult, String) {
        (liveFrame.wifi, try Self.response(liveFrame.wifi))
    }

    public func timeline(for date: Date, settings: AppSettings, now: Date = Date()) -> [TelemetrySample] {
        let calendar = Calendar.autoupdatingCurrent
        let start = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: now)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today), start >= yesterday, start <= today else {
            return []
        }
        let end = start == today ? now : today.addingTimeInterval(-1)
        let count = Int(end.timeIntervalSince(start) / 60)
        return (0...count).map { minute in
            let timestamp = start.addingTimeInterval(Double(minute) * 60)
            let frame = Self.frame(at: timestamp)
            return PowerMetricsNormalizer.normalize(es: frame.es, bat: frame.bat, mode: frame.mode, wifi: frame.wifi,
                                                    settings: settings, timestamp: timestamp)
        }
    }

    private struct Frame {
        let es: ESStatusResult
        let bat: BatStatusResult
        let mode: ESModeResult
        let wifi: WifiStatusResult
    }

    private static func frame(at date: Date, variation: Double = 0) -> Frame {
        let time = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute, .second], from: date)
        let minute = Double((time.hour ?? 0) * 60 + (time.minute ?? 0)) + Double(time.second ?? 0) / 60
        let outageStart = 8.0 * 60
        let outageEnd = 14.0 * 60 + 40
        let rated = 5120.0
        let wave = sin(minute / 12)
        let soc: Double
        let grid: Double
        let backup: Double
        let battery: Double
        let outage = minute >= outageStart && minute < outageEnd
        if outage {
            let elapsed = minute - outageStart
            soc = 100 - elapsed / (outageEnd - outageStart) * 48
            let spike = max(0, 1 - abs(elapsed.truncatingRemainder(dividingBy: 63) - 25) / 3.5)
            backup = 265 + 62 * wave + 20 * sin(minute / 3) + 1270 * spike + 9 * variation
            grid = 0
            battery = -backup
        } else {
            let recovered = minute >= outageEnd ? 52 + (minute - outageEnd) * (2050 / 60) / rated * 100 : 100
            soc = min(100, recovered)
            backup = 200 + 40 * wave + 10 * sin(minute / 4) + 8 * variation
            grid = soc < 100 ? -2050 + 12 * variation : 0
            battery = -grid
        }

        return Frame(
            es: ESStatusResult(id: 0, batSoc: FlexibleDouble(soc), batCap: FlexibleDouble(rated),
                               pvPower: FlexibleDouble(0), ongridPower: FlexibleDouble(grid),
                               offgridPower: FlexibleDouble(backup), batPower: FlexibleDouble(battery)),
            bat: BatStatusResult(id: 0, soc: FlexibleDouble(soc), chargFlag: soc < 100, dischrgFlag: true,
                                 batTemp: FlexibleDouble(27 + 1.4 * wave), ratedCapacity: FlexibleDouble(rated)),
            mode: ESModeResult(id: 0, mode: FlexibleString(outage ? "Backup" : "UPS"), ongridPower: FlexibleDouble(grid),
                               offgridPower: FlexibleDouble(backup), batSoc: FlexibleDouble(soc), ctState: 1),
            wifi: WifiStatusResult(id: 0, ssid: "Marstek Demo", rssi: -56 + Int((variation * 3).rounded()),
                                   staIp: Self.device.ip)
        )
    }

    private static func response<Value: Encodable>(_ result: Value) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(DemoResponse(result: result)), as: UTF8.self)
    }

    private struct DemoResponse<Value: Encodable>: Encodable {
        let id = 0
        let src = "venus-e-demo"
        let result: Value
    }
}
