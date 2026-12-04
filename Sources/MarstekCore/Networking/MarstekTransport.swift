import Foundation

public protocol MarstekTransport: Sendable {
    func discoverDevices(port: UInt16, timeout: TimeInterval) async throws -> [MarstekDeviceInfo]
    func getDevice(ip: String, port: UInt16) async throws -> (MarstekDeviceInfo, String)
    func getESStatus(ip: String, port: UInt16) async throws -> (ESStatusResult, String)
    func getBatStatus(ip: String, port: UInt16) async throws -> (BatStatusResult, String)
    func getESMode(ip: String, port: UInt16) async throws -> (ESModeResult, String)
    func getWifiStatus(ip: String, port: UInt16) async throws -> (WifiStatusResult, String)
}

public extension MarstekTransport {
    func discoverDevices(port: UInt16) async throws -> [MarstekDeviceInfo] {
        try await discoverDevices(port: port, timeout: 2.5)
    }
}
