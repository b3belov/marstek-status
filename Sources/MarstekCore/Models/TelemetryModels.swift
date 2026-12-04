import Foundation

public enum PowerFlowState: String, Codable, Sendable, Equatable {
    case charging, discharging, upsBypass, idle
}

public struct TelemetrySample: Codable, Sendable, Equatable, Identifiable {
    public let timestamp: Date
    public let soc: Double
    public let remainingWh: Double
    public let ratedWh: Double
    public let netBatteryW: Double
    public let ongridW: Double
    public let offgridW: Double
    public let pvW: Double
    public let chargingW: Double
    public let gridDischargingW: Double
    public let backupLoadW: Double
    public let batTempC: Double?
    public let mode: String?
    public let rssi: Int?
    public let ssid: String?
    public let chargFlag: Bool?
    public let dischrgFlag: Bool?
    public let totalGridInputWh: Double?
    public let totalGridOutputWh: Double?
    public let totalLoadWh: Double?
    public let totalPvEnergyRaw: Double?
    public let flowState: PowerFlowState

    public var id: Date { timestamp }

    public func estimatedTime(reserveSocPercent: Int) -> String? {
        let hours: Double
        let charging = netBatteryW >= 25
        if charging {
            hours = max(0, ratedWh - remainingWh) / netBatteryW
        } else if netBatteryW <= -25 {
            let reserveWh = ratedWh * Double(reserveSocPercent) / 100
            hours = max(0, remainingWh - reserveWh) / abs(netBatteryW)
        } else {
            return nil
        }
        guard hours.isFinite, hours <= 99 else { return ">99h" }
        let minutes = Int((hours * 60).rounded(.down))
        let duration = minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
        return charging ? "Full in \(duration)" : "~\(duration) left"
    }
}

public enum PowerMetricsNormalizer {
    public static func normalize(es: ESStatusResult?, bat: BatStatusResult?, mode: ESModeResult?,
                                 wifi: WifiStatusResult?, settings: AppSettings,
                                 timestamp: Date = Date()) -> TelemetrySample {
        let soc = min(100, max(0, es?.batSoc?.doubleValue ?? bat?.soc?.doubleValue ?? mode?.batSoc?.doubleValue ?? 0))
        let temperature = bat?.batTemp.map { $0.doubleValue > 100 ? $0.doubleValue / 10 : $0.doubleValue }
        let ratedWh = positive(bat?.ratedCapacity) ?? positive(es?.batCap) ?? 5120
        let estimatedWh = ratedWh * soc / 100
        let remainingWh: Double
        if let capacity = positive(bat?.batCapacity), capacity <= ratedWh * 1.15,
           abs(capacity - estimatedWh) <= ratedWh * 0.25 {
            remainingWh = capacity
        } else {
            remainingWh = estimatedWh
        }

        let ongridW = es?.ongridPower?.doubleValue ?? mode?.ongridPower?.doubleValue ?? 0
        let offgridW = max(0, es?.offgridPower?.doubleValue ?? mode?.offgridPower?.doubleValue ?? 0)
        let pvW = max(0, es?.pvPower?.doubleValue ?? 0)
        let netBatteryW: Double
        if let raw = es?.batPower?.doubleValue, abs(raw) <= 6000, !(abs(raw) < 1 && abs(ongridW) >= 20) {
            netBatteryW = settings.invertBatteryPower ? -raw : raw
        } else if abs(ongridW) >= 10 || pvW >= 10 {
            netBatteryW = offgridW > 0 && abs(ongridW) < 1 ? -offgridW : -ongridW + pvW
        } else if offgridW >= 10 {
            netBatteryW = soc >= 99.5 && bat?.chargFlag == false ? 0 : -offgridW
        } else {
            netBatteryW = 0
        }

        let flowState: PowerFlowState
        switch netBatteryW {
        case 15...: flowState = .charging
        case ...(-15): flowState = .discharging
        default: flowState = offgridW >= 15 ? .upsBypass : .idle
        }

        return TelemetrySample(
            timestamp: timestamp, soc: soc, remainingWh: remainingWh, ratedWh: ratedWh,
            netBatteryW: netBatteryW, ongridW: ongridW, offgridW: offgridW, pvW: pvW,
            chargingW: max(0, -ongridW) + pvW, gridDischargingW: max(0, ongridW), backupLoadW: offgridW,
            batTempC: temperature, mode: mode?.mode?.stringValue, rssi: wifi?.rssi, ssid: wifi?.ssid,
            chargFlag: bat?.chargFlag, dischrgFlag: bat?.dischrgFlag,
            totalGridInputWh: es?.totalGridInputEnergy?.doubleValue,
            totalGridOutputWh: es?.totalGridOutputEnergy?.doubleValue,
            totalLoadWh: es?.totalLoadEnergy?.doubleValue, totalPvEnergyRaw: es?.totalPvEnergy?.doubleValue,
            flowState: flowState
        )
    }

    private static func positive(_ value: FlexibleDouble?) -> Double? {
        guard let number = value?.doubleValue, number > 0 else { return nil }
        return number
    }
}
