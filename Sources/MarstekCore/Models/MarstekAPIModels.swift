import Foundation

public struct FlexibleDouble: Codable, Sendable, Equatable {
    public let doubleValue: Double

    public init(_ value: Double) { doubleValue = value }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Double.self), value.isFinite {
            doubleValue = value
        } else if let string = try? container.decode(String.self),
                  let value = Double(string.trimmingCharacters(in: .whitespacesAndNewlines)), value.isFinite {
            doubleValue = value
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected a finite number or numeric string")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(doubleValue)
    }
}

public struct FlexibleString: Codable, Sendable, Equatable {
    public let stringValue: String

    public init(_ value: String) { stringValue = value }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            stringValue = value
        } else if let value = try? container.decode(Int.self) {
            stringValue = String(value)
        } else {
            stringValue = try String(container.decode(Double.self))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(stringValue)
    }
}

public enum MarstekReadOnlyMethod: String, CaseIterable, Codable, Sendable, Equatable {
    case getDevice = "Marstek.GetDevice"
    case esGetStatus = "ES.GetStatus"
    case batGetStatus = "Bat.GetStatus"
    case esGetMode = "ES.GetMode"
    case wifiGetStatus = "Wifi.GetStatus"
}

public struct RPCRequest<Params: Encodable & Sendable>: Encodable, Sendable {
    public let id: Int
    public let method: MarstekReadOnlyMethod
    public let params: Params

    public init(id: Int, method: MarstekReadOnlyMethod, params: Params) {
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct RPCError: Codable, Sendable, LocalizedError, Equatable {
    public let code: Int
    public let message: String?
    public let data: FlexibleString?

    public init(code: Int, message: String? = nil, data: FlexibleString? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }

    public var errorDescription: String? {
        let detail = data.map { " (\($0.stringValue))" } ?? ""
        return "\(message ?? "Marstek API error") [\(code)]\(detail)"
    }
}

public struct RPCResponse<ResultType: Decodable & Sendable>: Decodable, Sendable {
    public let id: Int?
    public let method: String?
    public let src: String?
    public let result: ResultType?
    public let error: RPCError?
}

public protocol MarstekValidatablePayload {
    var hasExpectedPayload: Bool { get }
}

public struct EmptyOrBleMacParams: Encodable, Sendable {
    public let bleMac: String

    public init(bleMac: String = "0") { self.bleMac = bleMac }

    private enum CodingKeys: String, CodingKey {
        case bleMac = "ble_mac"
    }
}

public struct InstanceIDParams: Encodable, Sendable {
    public let id: Int

    public init(id: Int = 0) { self.id = id }
}

public struct MarstekDeviceInfo: Codable, Sendable, Equatable, Identifiable, MarstekValidatablePayload {
    public var device: String?
    public var ver: Int?
    public var bleMac: String?
    public var wifiMac: String?
    public var wifiName: String?
    public var ip: String?
    public var src: String?
    private let fallbackID = UUID().uuidString

    public var id: String { bleMac ?? ip ?? fallbackID }
    public var hasExpectedPayload: Bool { device != nil || bleMac != nil || wifiMac != nil }

    public var identityMACs: [String] {
        let sourceMAC = src?.split(separator: "-").last.map(String.init)
        return [bleMac, wifiMac, sourceMAC].compactMap { value in
            guard let value else { return nil }
            let mac = value.lowercased().filter { $0 != ":" && $0 != "-" }
            guard mac.wholeMatch(of: /[0-9a-f]{12}/) != nil,
                  mac != "000000000000", mac != "ffffffffffff" else { return nil }
            return mac
        }
    }

    public init(device: String? = nil, ver: Int? = nil, bleMac: String? = nil, wifiMac: String? = nil,
                wifiName: String? = nil, ip: String? = nil, src: String? = nil) {
        self.device = device
        self.ver = ver
        self.bleMac = bleMac
        self.wifiMac = wifiMac
        self.wifiName = wifiName
        self.ip = ip
        self.src = src
    }

    private enum CodingKeys: String, CodingKey {
        case device, ver, ip, src
        case bleMac = "ble_mac"
        case wifiMac = "wifi_mac"
        case wifiName = "wifi_name"
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.device == rhs.device && lhs.ver == rhs.ver && lhs.bleMac == rhs.bleMac &&
        lhs.wifiMac == rhs.wifiMac && lhs.wifiName == rhs.wifiName && lhs.ip == rhs.ip && lhs.src == rhs.src
    }
}

public struct ESStatusResult: Codable, Sendable, Equatable, MarstekValidatablePayload {
    public let id: Int?
    public let batSoc: FlexibleDouble?
    public let batCap: FlexibleDouble?
    public let pvPower: FlexibleDouble?
    public let ongridPower: FlexibleDouble?
    public let offgridPower: FlexibleDouble?
    public let batPower: FlexibleDouble?
    public let totalPvEnergy: FlexibleDouble?
    public let totalGridOutputEnergy: FlexibleDouble?
    public let totalGridInputEnergy: FlexibleDouble?
    public let totalLoadEnergy: FlexibleDouble?

    public var hasExpectedPayload: Bool {
        batSoc != nil || ongridPower != nil || offgridPower != nil || batPower != nil || batCap != nil
    }

    public init(id: Int? = nil, batSoc: FlexibleDouble? = nil, batCap: FlexibleDouble? = nil,
                pvPower: FlexibleDouble? = nil, ongridPower: FlexibleDouble? = nil, offgridPower: FlexibleDouble? = nil,
                batPower: FlexibleDouble? = nil, totalPvEnergy: FlexibleDouble? = nil,
                totalGridOutputEnergy: FlexibleDouble? = nil, totalGridInputEnergy: FlexibleDouble? = nil,
                totalLoadEnergy: FlexibleDouble? = nil) {
        self.id = id
        self.batSoc = batSoc
        self.batCap = batCap
        self.pvPower = pvPower
        self.ongridPower = ongridPower
        self.offgridPower = offgridPower
        self.batPower = batPower
        self.totalPvEnergy = totalPvEnergy
        self.totalGridOutputEnergy = totalGridOutputEnergy
        self.totalGridInputEnergy = totalGridInputEnergy
        self.totalLoadEnergy = totalLoadEnergy
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case batSoc = "bat_soc"
        case batCap = "bat_cap"
        case pvPower = "pv_power"
        case ongridPower = "ongrid_power"
        case offgridPower = "offgrid_power"
        case batPower = "bat_power"
        case totalPvEnergy = "total_pv_energy"
        case totalGridOutputEnergy = "total_grid_output_energy"
        case totalGridInputEnergy = "total_grid_input_energy"
        case totalLoadEnergy = "total_load_energy"
    }
}

public struct BatStatusResult: Codable, Sendable, Equatable, MarstekValidatablePayload {
    public let id: Int?
    public let soc: FlexibleDouble?
    public let chargFlag: Bool?
    public let dischrgFlag: Bool?
    public let batTemp: FlexibleDouble?
    public let batCapacity: FlexibleDouble?
    public let ratedCapacity: FlexibleDouble?

    public var hasExpectedPayload: Bool {
        soc != nil || batTemp != nil || batCapacity != nil || ratedCapacity != nil || chargFlag != nil || dischrgFlag != nil
    }

    public init(id: Int? = nil, soc: FlexibleDouble? = nil, chargFlag: Bool? = nil, dischrgFlag: Bool? = nil,
                batTemp: FlexibleDouble? = nil, batCapacity: FlexibleDouble? = nil, ratedCapacity: FlexibleDouble? = nil) {
        self.id = id
        self.soc = soc
        self.chargFlag = chargFlag
        self.dischrgFlag = dischrgFlag
        self.batTemp = batTemp
        self.batCapacity = batCapacity
        self.ratedCapacity = ratedCapacity
    }

    private enum CodingKeys: String, CodingKey {
        case id, soc
        case chargFlag = "charg_flag"
        case dischrgFlag = "dischrg_flag"
        case batTemp = "bat_temp"
        case batCapacity = "bat_capacity"
        case ratedCapacity = "rated_capacity"
    }
}

public struct ESModeResult: Codable, Sendable, Equatable, MarstekValidatablePayload {
    public let id: Int?
    public let mode: FlexibleString?
    public let ongridPower: FlexibleDouble?
    public let offgridPower: FlexibleDouble?
    public let batSoc: FlexibleDouble?
    public let ctState: Int?
    public let aPower: FlexibleDouble?
    public let bPower: FlexibleDouble?
    public let cPower: FlexibleDouble?
    public let totalPower: FlexibleDouble?
    public let inputEnergy: FlexibleDouble?
    public let outputEnergy: FlexibleDouble?

    public var hasExpectedPayload: Bool { mode != nil || ctState != nil || totalPower != nil }

    public init(id: Int? = nil, mode: FlexibleString? = nil, ongridPower: FlexibleDouble? = nil,
                offgridPower: FlexibleDouble? = nil, batSoc: FlexibleDouble? = nil, ctState: Int? = nil,
                aPower: FlexibleDouble? = nil, bPower: FlexibleDouble? = nil, cPower: FlexibleDouble? = nil,
                totalPower: FlexibleDouble? = nil, inputEnergy: FlexibleDouble? = nil, outputEnergy: FlexibleDouble? = nil) {
        self.id = id
        self.mode = mode
        self.ongridPower = ongridPower
        self.offgridPower = offgridPower
        self.batSoc = batSoc
        self.ctState = ctState
        self.aPower = aPower
        self.bPower = bPower
        self.cPower = cPower
        self.totalPower = totalPower
        self.inputEnergy = inputEnergy
        self.outputEnergy = outputEnergy
    }

    private enum CodingKeys: String, CodingKey {
        case id, mode
        case ongridPower = "ongrid_power"
        case offgridPower = "offgrid_power"
        case batSoc = "bat_soc"
        case ctState = "ct_state"
        case aPower = "a_power"
        case bPower = "b_power"
        case cPower = "c_power"
        case totalPower = "total_power"
        case inputEnergy = "input_energy"
        case outputEnergy = "output_energy"
    }
}

public struct WifiStatusResult: Codable, Sendable, Equatable, MarstekValidatablePayload {
    public let id: Int?
    public let wifiMac: String?
    public let ssid: String?
    public let rssi: Int?
    public let staIp: String?
    public let staGate: String?
    public let staMask: String?
    public let staDns: String?

    public var hasExpectedPayload: Bool { ssid != nil || rssi != nil || wifiMac != nil || staIp != nil }

    public init(id: Int? = nil, wifiMac: String? = nil, ssid: String? = nil, rssi: Int? = nil,
                staIp: String? = nil, staGate: String? = nil, staMask: String? = nil, staDns: String? = nil) {
        self.id = id
        self.wifiMac = wifiMac
        self.ssid = ssid
        self.rssi = rssi
        self.staIp = staIp
        self.staGate = staGate
        self.staMask = staMask
        self.staDns = staDns
    }

    private enum CodingKeys: String, CodingKey {
        case id, ssid, rssi
        case wifiMac = "wifi_mac"
        case staIp = "sta_ip"
        case staGate = "sta_gate"
        case staMask = "sta_mask"
        case staDns = "sta_dns"
    }
}
