import Foundation
import MarstekCore
import Testing

@Test func mixedWireTypesDecode() throws {
    let data = Data(#"{"id":3,"src":"venus","result":{"bat_soc":"74.5","bat_cap":5120,"ongrid_power":-2050.25,"offgrid_power":null,"total_grid_input_energy":"3200"}}"#.utf8)
    let response = try JSONDecoder().decode(RPCResponse<ESStatusResult>.self, from: data)
    let status = try #require(response.result)
    #expect(response.id == 3)
    #expect(response.method == nil)
    #expect(response.src == "venus")
    #expect(status.hasExpectedPayload)
    #expect(status.batSoc?.doubleValue == 74.5)
    #expect(status.batCap?.doubleValue == 5120)
    #expect(status.ongridPower?.doubleValue == -2050.25)
    #expect(status.offgridPower == nil)
    #expect(status.totalGridInputEnergy?.doubleValue == 3200)
}

@Test func numericModesAndRPCErrorDataDecode() throws {
    let decoder = JSONDecoder()
    let response = try decoder.decode(RPCResponse<ESModeResult>.self,
                                      from: Data(#"{"id":0,"error":{"code":-32700,"message":"Parse error","data":402}}"#.utf8))
    let mode = try decoder.decode(ESModeResult.self, from: Data(#"{"mode":2.5,"ct_state":1,"a_power":"42"}"#.utf8))
    #expect(response.result == nil)
    #expect(response.error == RPCError(code: -32700, message: "Parse error", data: FlexibleString("402")))
    #expect(mode.mode?.stringValue == "2.5")
    #expect(mode.ctState == 1)
    #expect(mode.aPower?.doubleValue == 42)
    #expect(throws: DecodingError.self) {
        try decoder.decode(FlexibleDouble.self, from: Data(#""NaN""#.utf8))
    }
}

@Test func deviceIdentityAndDiscoveryParameters() throws {
    let decoded = try JSONDecoder().decode(MarstekDeviceInfo.self,
                                           from: Data(#"{"device":"Venus E","ble_mac":"abc","wifi_name":"LAN","ip":"192.168.1.10"}"#.utf8))
    #expect(decoded.id == "abc")
    #expect(decoded.wifiName == "LAN")
    #expect(decoded.hasExpectedPayload)
    let unknown = MarstekDeviceInfo()
    #expect(unknown.id == unknown.id)
    #expect(UUID(uuidString: unknown.id) != nil)
    #expect(!unknown.hasExpectedPayload)

    let request = RPCRequest(id: 0, method: .getDevice, params: EmptyOrBleMacParams())
    let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])
    #expect(json["id"] as? Int == 0)
    #expect(json["method"] as? String == "Marstek.GetDevice")
    #expect(json["params"] as? [String: String] == ["ble_mac": "0"])
}

@Test func rpcMethodsAreReadOnly() {
    let methods = MarstekReadOnlyMethod.allCases.map(\.rawValue)
    #expect(Set(methods) == ["Marstek.GetDevice", "ES.GetStatus", "Bat.GetStatus", "ES.GetMode", "Wifi.GetStatus"])
    for method in methods {
        let name = method.split(separator: ".").last
        #expect(name?.hasPrefix("Get") == true)
        for forbidden in ["set", "reset", "ctrl", "adv", "dod"] {
            #expect(!method.lowercased().contains(forbidden))
        }
    }
}

@Test func statusPayloadIsRejectedByOtherResultTypes() throws {
    let data = Data(#"{"id":0,"result":{"id":0,"bat_soc":74,"ongrid_power":0,"offgrid_power":100,"bat_power":-100}}"#.utf8)
    let decoder = JSONDecoder()
    let battery = try #require(decoder.decode(RPCResponse<BatStatusResult>.self, from: data).result)
    let mode = try #require(decoder.decode(RPCResponse<ESModeResult>.self, from: data).result)
    let wifi = try #require(decoder.decode(RPCResponse<WifiStatusResult>.self, from: data).result)
    #expect(!battery.hasExpectedPayload)
    #expect(!mode.hasExpectedPayload)
    #expect(!wifi.hasExpectedPayload)
    #expect(BatStatusResult(chargFlag: false).hasExpectedPayload)
    #expect(ESModeResult(ctState: 0).hasExpectedPayload)
    #expect(WifiStatusResult(rssi: 0).hasExpectedPayload)
}

@Test func echoedMethodsDecodeSeparatelyFromResults() throws {
    let request = RPCRequest(id: 1, method: .esGetStatus, params: InstanceIDParams())
    let data = try JSONEncoder().encode(request)
    let echo = try JSONDecoder().decode(RPCResponse<ESStatusResult>.self, from: data)
    #expect(echo.method == MarstekReadOnlyMethod.esGetStatus.rawValue)
    #expect(echo.result == nil)
}
