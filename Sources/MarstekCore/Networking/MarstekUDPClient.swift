import Darwin
import Dispatch
import Foundation
import os

public enum MarstekTransportError: LocalizedError, Sendable {
    case invalidAddress(String)
    case timeout(MarstekReadOnlyMethod)
    case socket(operation: String, code: Int32)

    public var errorDescription: String? {
        switch self {
        case let .invalidAddress(address): "Enter a valid IPv4 address or hostname (received \(address))."
        case let .timeout(method): "No response to \(method.rawValue) from the device."
        case let .socket(operation, code): "UDP \(operation) failed (\(String(cString: strerror(code))))."
        }
    }
}

public actor MarstekUDPClient: MarstekTransport {
    private final class ManagedSocket: @unchecked Sendable {
        let fd: Int32
        let port: UInt16

        init(fd: Int32, port: UInt16) {
            self.fd = fd
            self.port = port
        }

        deinit { Darwin.close(fd) }
    }

    private let clock = ContinuousClock()
    private let ioQueue = DispatchQueue(label: "com.marstekstatus.udp", qos: .utility)
    private var activeSocket: ManagedSocket?
    private var lastSend: ContinuousClock.Instant?
    private var requestID: UInt16 = 0
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init() {}

    public func discoverDevices(port: UInt16, timeout: TimeInterval = 2.5) async throws -> [MarstekDeviceInfo] {
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        let descriptor = try socket(for: port)
        let request = RPCRequest(id: 0, method: .getDevice, params: EmptyOrBleMacParams())
        let payload = try JSONEncoder().encode(request)
        let broadcast = try Self.address(ip: "255.255.255.255", port: port)
        let destinations = [broadcast] + Self.directedBroadcasts(port: port)
        var sent = false
        var sendError: MarstekTransportError?
        // Keep the socket open for the whole burst if an individual interface send fails.
        defer { if sendError != nil { activeSocket = nil } }
        try await waitForSendSlot()
        Self.drainSocket(descriptor)
        for destination in destinations {
            do {
                try send(payload, to: destination, using: descriptor)
                sent = true
            } catch let error as MarstekTransportError {
                sendError = error
            }
        }
        if !sent, let sendError { throw sendError }

        let deadline = clock.now.advanced(by: .seconds(max(0, timeout)))
        var devices: [MarstekDeviceInfo] = []
        while let packet = try await receive(from: descriptor, until: deadline) {
            guard let response = try? JSONDecoder().decode(RPCResponse<MarstekDeviceInfo>.self, from: packet.data),
                  response.method == nil,
                  var device = response.result, device.hasExpectedPayload else { continue }
            // The sender is reachable on this LAN even if firmware reports a stale interface address.
            device.ip = Self.ipString(packet.sender.sin_addr) ?? device.ip
            device.src = device.src ?? response.src
            let identity = Set(device.identityMACs)
            if !devices.contains(where: { existing in
                !identity.isDisjoint(with: existing.identityMACs) ||
                    (device.ip != nil && existing.ip == device.ip)
            }) {
                devices.append(device)
            }
        }
        return devices
    }

    public func getDevice(ip: String, port: UInt16) async throws -> (MarstekDeviceInfo, String) {
        let (result, source, raw): (MarstekDeviceInfo, String?, String) = try await sendRPC(
            ip: ip, port: port, method: .getDevice, params: EmptyOrBleMacParams()
        )
        var device = result
        if device.ip?.isEmpty != false { device.ip = ip }
        device.src = device.src ?? source
        return (device, raw)
    }

    public func getESStatus(ip: String, port: UInt16) async throws -> (ESStatusResult, String) {
        try await getStatus(ip: ip, port: port, method: .esGetStatus)
    }

    public func getBatStatus(ip: String, port: UInt16) async throws -> (BatStatusResult, String) {
        try await getStatus(ip: ip, port: port, method: .batGetStatus)
    }

    public func getESMode(ip: String, port: UInt16) async throws -> (ESModeResult, String) {
        try await getStatus(ip: ip, port: port, method: .esGetMode)
    }

    public func getWifiStatus(ip: String, port: UInt16) async throws -> (WifiStatusResult, String) {
        try await getStatus(ip: ip, port: port, method: .wifiGetStatus)
    }

    private func getStatus<Result: Decodable & Sendable & MarstekValidatablePayload>(
        ip: String, port: UInt16, method: MarstekReadOnlyMethod
    ) async throws -> (Result, String) {
        let (result, _, raw): (Result, String?, String) = try await sendRPC(
            ip: ip, port: port, method: method, params: InstanceIDParams()
        )
        return (result, raw)
    }

    private func sendRPC<Params: Encodable & Sendable, Result: Decodable & Sendable & MarstekValidatablePayload>(
        ip: String, port: UInt16, method: MarstekReadOnlyMethod, params: Params
    ) async throws -> (Result, String?, String) {
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        let destination = try await performIO { _ in try Self.address(ip: ip, port: port) }
        let descriptor = try socket(for: port)
        // The battery echoes only 16 bits. Leave zero available for discovery.
        requestID = requestID == .max ? 1 : requestID + 1
        let request = RPCRequest(id: Int(requestID), method: method, params: params)
        let payload = try JSONEncoder().encode(request)
        for attempt in 0...2 {
            if attempt > 0 { try await clock.sleep(for: .milliseconds(750 * attempt)) }
            try await waitForSendSlot()
            if attempt == 0 { Self.drainSocket(descriptor) }
            do {
                try send(payload, to: destination, using: descriptor)
            } catch let error as MarstekTransportError {
                activeSocket = nil
                throw error
            }
            let deadline = clock.now.advanced(by: .milliseconds(3500))
            while let packet = try await receive(from: descriptor, until: deadline) {
                guard packet.sender.sin_addr.s_addr == destination.sin_addr.s_addr,
                      let response = try? JSONDecoder().decode(RPCResponse<Result>.self, from: packet.data),
                      response.method == nil,
                      response.id == request.id || response.id == 0 || response.id == nil else { continue }
                if let error = response.error { throw error }
                if let result = response.result, result.hasExpectedPayload {
                    return (result, response.src, String(decoding: packet.data, as: UTF8.self))
                }
            }
        }
        throw MarstekTransportError.timeout(method)
    }

    // Actor methods are reentrant at awaits. Hold the turn across an entire exchange.
    private func acquire() async {
        if busy {
            await withCheckedContinuation { waiters.append($0) }
        } else {
            busy = true
        }
    }

    private func release() {
        if waiters.isEmpty {
            busy = false
        } else {
            waiters.removeFirst().resume()
        }
    }

    private func waitForSendSlot() async throws {
        if let lastSend {
            try await clock.sleep(until: lastSend.advanced(by: .milliseconds(1000)))
        }
    }

    private func send(_ data: Data, to destination: sockaddr_in, using descriptor: Int32) throws {
        try Task.checkCancellation()
        var address = destination
        let count = data.withUnsafeBytes { buffer in
            withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.sendto(descriptor, buffer.baseAddress, buffer.count, 0, $0, Self.addressLength)
                }
            }
        }
        let code = errno
        lastSend = clock.now
        guard count == data.count else { throw MarstekTransportError.socket(operation: "send", code: code) }
    }

    private func performIO<Value: Sendable>(
        _ operation: @escaping @Sendable (OSAllocatedUnfairLock<Bool>) throws -> Value
    ) async throws -> Value {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        let queue = ioQueue
        let value: Value = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async {
                    let result = Result {
                        if cancelled.withLock({ $0 }) { throw CancellationError() }
                        return try operation(cancelled)
                    }
                    continuation.resume(with: result)
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
        try Task.checkCancellation()
        return value
    }

    private func receive(from descriptor: Int32, until deadline: ContinuousClock.Instant) async throws
        -> (data: Data, sender: sockaddr_in)? {
        do {
            return try await performIO { cancelled in
                try Self.receivePacket(from: descriptor, until: deadline, cancelled: cancelled)
            }
        } catch {
            if !(error is CancellationError) { activeSocket = nil }
            throw error
        }
    }

    private static func receivePacket(from descriptor: Int32, until deadline: ContinuousClock.Instant,
                                      cancelled: OSAllocatedUnfairLock<Bool>) throws -> (data: Data, sender: sockaddr_in)? {
        let clock = ContinuousClock()
        var info = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
        while true {
            if cancelled.withLock({ $0 }) { throw CancellationError() }
            let remaining = clock.now.duration(to: deadline)
            guard remaining > .zero else { return nil }
            let slice = Int32(max(1, min(remaining, .milliseconds(50)).components.attoseconds / 1_000_000_000_000_000))
            let ready = Darwin.poll(&info, 1, slice)
            if ready < 0, errno != EINTR { throw Self.socketError("poll") }
            if ready > 0, info.revents & Int16(POLLIN) != 0 {
                var sender = sockaddr_in()
                var length = Self.addressLength
                var bytes = [UInt8](repeating: 0, count: 65_507)
                let count = bytes.withUnsafeMutableBytes { buffer in
                    withUnsafeMutablePointer(to: &sender) { pointer in
                        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            Darwin.recvfrom(descriptor, buffer.baseAddress, buffer.count, 0, $0, &length)
                        }
                    }
                }
                if count >= 0 { return (Data(bytes.prefix(count)), sender) }
                if errno != EAGAIN, errno != EWOULDBLOCK, errno != EINTR { throw Self.socketError("receive") }
            } else if ready > 0 {
                throw MarstekTransportError.socket(operation: "poll", code: EIO)
            }
        }
    }

    private static let addressLength = socklen_t(MemoryLayout<sockaddr_in>.size)

    private func socket(for port: UInt16) throws -> Int32 {
        if let activeSocket, activeSocket.port == port { return activeSocket.fd }
        activeSocket = nil
        let socket = ManagedSocket(fd: try Self.openSocket(port: port), port: port)
        activeSocket = socket
        return socket.fd
    }

    private static func drainSocket(_ descriptor: Int32) {
        var byte: UInt8 = 0
        for _ in 0..<64 {
            // A short read discards the remainder of the UDP datagram.
            guard Darwin.recvfrom(descriptor, &byte, 1, MSG_DONTWAIT, nil, nil) >= 0 else { return }
        }
    }

    private static func openSocket(port: UInt16) throws -> Int32 {
        let descriptor = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else { throw socketError("open") }
        do {
            var enabled: Int32 = 1
            for option in [SO_REUSEADDR, SO_REUSEPORT, SO_BROADCAST] {
                guard setsockopt(descriptor, SOL_SOCKET, option, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
                    throw socketError("configure")
                }
            }
            let flags = fcntl(descriptor, F_GETFL)
            guard flags != -1, fcntl(descriptor, F_SETFL, flags | O_NONBLOCK) != -1 else {
                throw socketError("set nonblocking mode")
            }
            let result = bindSocket(descriptor, port: port)
            if result != 0 {
                let code = errno
                guard code == EADDRINUSE || code == EACCES else {
                    throw MarstekTransportError.socket(operation: "bind", code: code)
                }
                guard bindSocket(descriptor, port: 0) == 0 else { throw socketError("bind to an ephemeral port") }
            }
            return descriptor
        } catch {
            Darwin.close(descriptor)
            throw error
        }
    }

    private static func bindSocket(_ descriptor: Int32, port: UInt16) -> Int32 {
        var address = sockaddr_in(sin_len: UInt8(addressLength), sin_family: sa_family_t(AF_INET), sin_port: port.bigEndian,
                                  sin_addr: in_addr(s_addr: INADDR_ANY), sin_zero: (0, 0, 0, 0, 0, 0, 0, 0))
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(descriptor, $0, addressLength)
            }
        }
    }

    private static func address(ip: String, port: UInt16) throws -> sockaddr_in {
        guard !ip.isEmpty, AppSettings.isValidHost(ip) else { throw MarstekTransportError.invalidAddress(ip) }
        var address = sockaddr_in()
        address.sin_len = UInt8(addressLength)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        if inet_pton(AF_INET, ip, &address.sin_addr) == 1 { return address }

        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        var resolved: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(ip, nil, &hints, &resolved) == 0, let resolved else {
            throw MarstekTransportError.invalidAddress(ip)
        }
        defer { freeaddrinfo(resolved) }
        guard let socketAddress = resolved.pointee.ai_addr, resolved.pointee.ai_addrlen >= addressLength else {
            throw MarstekTransportError.invalidAddress(ip)
        }
        address.sin_addr = socketAddress.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
        return address
    }

    private static func ipString(_ address: in_addr) -> String? {
        var address = address
        var bytes = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &address, &bytes, socklen_t(bytes.count)) != nil else { return nil }
        return String(decoding: bytes.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func directedBroadcasts(port: UInt16) -> [sockaddr_in] {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0 else { return [] }
        defer { freeifaddrs(first) }
        var seen: Set<UInt32> = [INADDR_BROADCAST]
        var broadcasts: [sockaddr_in] = []
        var next = first
        while let entry = next?.pointee {
            next = entry.ifa_next
            let flags = Int32(entry.ifa_flags)
            guard flags & (IFF_UP | IFF_RUNNING | IFF_BROADCAST) == (IFF_UP | IFF_RUNNING | IFF_BROADCAST),
                  flags & IFF_LOOPBACK == 0,
                  let address = entry.ifa_addr, address.pointee.sa_family == AF_INET,
                  let mask = entry.ifa_netmask, mask.pointee.sa_family == AF_INET else { continue }
            var result = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            let netmask = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            result.sin_addr.s_addr |= ~netmask
            result.sin_port = port.bigEndian
            if seen.insert(result.sin_addr.s_addr).inserted { broadcasts.append(result) }
        }
        return broadcasts
    }

    private static func socketError(_ operation: String) -> MarstekTransportError {
        .socket(operation: operation, code: errno)
    }
}
