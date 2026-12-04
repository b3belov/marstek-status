import CoreBluetooth
import Foundation
import Observation

@MainActor @Observable
final class BluetoothDeviceLog: NSObject, @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate {
    enum Phase { case idle, scanning, choosing, reading }

    struct Device: Identifiable {
        let id: UUID
        let name: String
        let signal: Int?
        fileprivate let peripheral: CBPeripheral
    }

    struct Entry: Identifiable {
        let id: Int
        let timestamp: String
        let flag: UInt8
    }

    struct Log {
        let deviceName: String
        let entries: [Entry]
    }

    private static let serviceID = CBUUID(string: "FF00")
    private static let commandID = CBUUID(string: "FF01")
    private static let notificationID = CBUUID(string: "FF02")

    // Venus E event log format documented by rweijnen/marstek-venus-monitor.
    private static let logCommand: UInt8 = 0x13
    private static let logRequest: Data = {
        let header: [UInt8] = [0x73, 5, 0x23, logCommand]
        return Data(header + [header.reduce(0, ^)])
    }()
    private static let replyLength = 285

    private(set) var phase: Phase = .idle
    private(set) var devices: [Device] = []
    private(set) var log: Log?
    private(set) var errorMessage: String?

    @ObservationIgnored private var central: CBCentralManager?
    @ObservationIgnored private var selectedDevice: Device?
    @ObservationIgnored private var reply: [UInt8] = []
    @ObservationIgnored private var timeout: Task<Void, Never>?

    func findDevices() {
        guard phase == .idle || phase == .choosing else { return }
        guard Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil else {
            errorMessage = "Open the built MarstekStatus.app to read the device log."
            return
        }
        endSession()
        errorMessage = nil
        phase = .scanning
        setTimeout(.seconds(30)) { $0.fail("Bluetooth did not become ready. Check permissions and try again.") }
        central = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func readLog(from device: Device) {
        guard phase == .scanning || phase == .choosing, let central, central.state == .poweredOn else { return }
        if central.isScanning { central.stopScan() }
        phase = .reading
        devices = []
        log = nil
        errorMessage = nil
        selectedDevice = device
        setTimeout(.seconds(15)) { $0.fail("The battery did not return an event log. Try again near the battery.") }
        central.connect(device.peripheral)
    }

    func cancel() { endSession() }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central else { return }
        switch central.state {
        case .poweredOn:
            guard phase == .scanning, !central.isScanning else { return }
            // Some Venus E peripherals advertise their local name without listing the GATT service.
            central.scanForPeripherals(withServices: nil)
            setTimeout(.seconds(8)) { reader in
                if reader.devices.isEmpty {
                    reader.fail("No Venus E 3.0 found. Move closer to the battery and check that it is advertising Bluetooth.")
                } else {
                    reader.central?.stopScan()
                    reader.phase = .choosing
                }
            }
        case .unauthorized:
            if CBCentralManager.authorization != .notDetermined {
                fail("Allow Marstek Status under System Settings → Privacy & Security → Bluetooth.")
            }
        case .poweredOff:
            fail("Turn on Bluetooth to read the device log.")
        case .unsupported:
            fail("Bluetooth Low Energy is unavailable on this Mac.")
        case .unknown, .resetting:
            break
        @unknown default:
            fail("Bluetooth is unavailable.")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === self.central, phase == .scanning,
              let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? peripheral.name,
              name.uppercased().replacingOccurrences(of: "-", with: "_").hasPrefix("MST_VNSE3"),
              !devices.contains(where: { $0.id == peripheral.identifier }) else { return }
        let signal = RSSI.intValue == 127 ? nil : RSSI.intValue
        devices.append(Device(id: peripheral.identifier, name: name, signal: signal, peripheral: peripheral))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard central === self.central, peripheral === selectedDevice?.peripheral else { return }
        peripheral.delegate = self
        // The Venus devices may drop the connection if service discovery starts immediately.
        Task { [weak self, weak central, weak peripheral] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, let central, central === self.central,
                  let peripheral, peripheral === selectedDevice?.peripheral else { return }
            peripheral.discoverServices([Self.serviceID])
        }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        guard central === self.central, peripheral === selectedDevice?.peripheral else { return }
        fail(error?.localizedDescription ?? "Could not connect to the battery over Bluetooth.")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?) {
        guard central === self.central, peripheral === selectedDevice?.peripheral else { return }
        fail(error?.localizedDescription ?? "The battery disconnected before sending the event log.")
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard peripheral === selectedDevice?.peripheral else { return }
        guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == Self.serviceID }) else {
            fail(error?.localizedDescription ?? "The battery's Bluetooth log service is unavailable.")
            return
        }
        peripheral.discoverCharacteristics([Self.commandID, Self.notificationID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?) {
        guard peripheral === selectedDevice?.peripheral else { return }
        guard error == nil, let notifications = service.characteristics?.first(where: { $0.uuid == Self.notificationID }),
              !notifications.properties.intersection([.notify, .indicate]).isEmpty else {
            fail(error?.localizedDescription ?? "The battery cannot send Bluetooth log notifications.")
            return
        }
        peripheral.setNotifyValue(true, for: notifications)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard peripheral === selectedDevice?.peripheral, characteristic.uuid == Self.notificationID else { return }
        guard error == nil, characteristic.isNotifying,
              let command = characteristic.service?.characteristics?.first(where: { $0.uuid == Self.commandID }),
              !command.properties.intersection([.write, .writeWithoutResponse]).isEmpty else {
            fail(error?.localizedDescription ?? "The battery cannot receive the Bluetooth log request.")
            return
        }
        let writeType: CBCharacteristicWriteType = command.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        peripheral.writeValue(Self.logRequest, for: command, type: writeType)
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard peripheral === selectedDevice?.peripheral, characteristic.uuid == Self.commandID, let error else { return }
        fail(error.localizedDescription)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard let device = selectedDevice, peripheral === device.peripheral, characteristic.uuid == Self.notificationID else { return }
        if let error { fail(error.localizedDescription); return }
        guard let chunk = characteristic.value, !chunk.isEmpty else { return }
        reply.append(contentsOf: chunk)
        guard reply.count >= 4 else { return }
        guard reply[0] == 0x73, reply[2] == 0x23, reply[3] == Self.logCommand else {
            reply.removeAll()
            return
        }
        // This reply exceeds the one-byte length field and can arrive in several notifications.
        guard reply.count >= Self.replyLength else { return }
        guard reply.count == Self.replyLength, let entries = Self.parseEntries(reply) else {
            fail("The battery returned an unsupported Bluetooth event log format.")
            return
        }
        log = Log(deviceName: device.name, entries: entries)
        endSession()
    }

    private static func parseEntries(_ reply: [UInt8]) -> [Entry]? {
        let recordsStart = 4 + 14 // Frame header followed by the log header.
        let recordSize = 14
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        var entries: [Entry] = []
        var hasNonemptyRecord = false
        for offset in stride(from: recordsStart, to: reply.count - 1, by: recordSize) {
            let record = reply[offset..<(offset + recordSize)]
            if record.allSatisfy({ $0 == 0 }) || record.allSatisfy({ $0 == 0xff }) { continue }
            hasNonemptyRecord = true
            let year = Int(reply[offset]) | (Int(reply[offset + 1]) << 8)
            let month = Int(reply[offset + 2])
            let day = Int(reply[offset + 3])
            let hour = Int(reply[offset + 4])
            let minute = Int(reply[offset + 5])
            let fields = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
            guard (2000...2100).contains(year), fields.isValidDate(in: calendar) else { continue }
            let timestamp = String(format: "%04d-%02d-%02d %02d:%02d", year, month, day, hour, minute)
            entries.append(Entry(id: offset, timestamp: timestamp, flag: reply[offset + 6]))
        }
        if hasNonemptyRecord, entries.isEmpty { return nil }
        return entries.sorted { $0.timestamp > $1.timestamp }
    }

    private func setTimeout(_ duration: Duration, action: @escaping (BluetoothDeviceLog) -> Void) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: duration) }
            catch { return }
            if let self, !Task.isCancelled { action(self) }
        }
    }

    private func fail(_ message: String) {
        errorMessage = message
        endSession()
    }

    private func endSession() {
        timeout?.cancel()
        timeout = nil
        central?.delegate = nil
        if let central, central.isScanning { central.stopScan() }
        if let peripheral = selectedDevice?.peripheral {
            peripheral.delegate = nil
            if let central, central.state == .poweredOn { central.cancelPeripheralConnection(peripheral) }
        }
        central = nil
        selectedDevice = nil
        reply.removeAll()
        devices = []
        phase = .idle
    }
}
