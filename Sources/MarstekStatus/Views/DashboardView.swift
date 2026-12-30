import MarstekCore
import SwiftUI

struct DashboardView: View {
    let model: AppViewModel
    private static let relativeDateFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if !model.isOnline { connectionBanner }
                hero
                telemetry
                PowerHistoryChartView(model: model)
                energyTotals
            }
            .padding(15)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: PopoverRootView.maxBodyHeight)
        .accessibilityIdentifier("Dashboard")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(model.deviceName)
                .font(.headline)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Text(flowTitle)
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .foregroundStyle(statusColor)
                .background(statusColor.opacity(0.13), in: Capsule())
                .fixedSize()
            Spacer(minLength: 2)
            Button { model.refreshNow() } label: {
                if model.isPolling {
                    ProgressView().controlSize(.mini).frame(width: 15, height: 15)
                } else {
                    Image(systemName: "arrow.clockwise").frame(width: 15, height: 15)
                }
            }
            .disabled(model.isPolling || !model.isConfigured)
            .accessibilityLabel("Refresh Now")
            .help("Refresh Now")
            Button {
                model.page = .settings
            } label: {
                Image(systemName: "gearshape").frame(width: 15, height: 15)
            }
            .accessibilityLabel("Settings")
            .help("Settings")
            Button {
                model.page = .diagnostics
            } label: {
                Image(systemName: "waveform.path.ecg").frame(width: 15, height: 15)
            }
            .accessibilityLabel("Diagnostics")
            .help("Diagnostics")
        }
    }

    private var connectionBanner: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(bannerTitle, systemImage: model.isConfigured ? "wifi.exclamationmark" : "bolt.horizontal.circle")
                .font(.subheadline.weight(.semibold))
            if let error = model.pollError {
                Text(error).font(.caption).foregroundStyle(.secondary)
            } else if model.settings.automaticDiscoveryEnabled, let message = model.discoveryMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                if model.isConfigured {
                    Button("Retry Now") { model.refreshNow(force: true) }
                    Button("Settings") { model.page = .settings }
                } else {
                    Button("Configure Device") { model.page = .settings }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
    }

    private var bannerTitle: String {
        if model.settings.automaticDiscoveryEnabled, model.isDiscovering { return "Looking for a Marstek battery…" }
        if !model.isConfigured { return "Connect a Marstek device" }
        return model.isPolling ? "Connecting…" : "Device is offline"
    }

    private var hero: some View {
        let sample = model.sample
        return HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(sample.map { "\(Int($0.soc.rounded()))%" } ?? "—%")
                    .font(.system(size: 36, weight: .semibold, design: .rounded).monospacedDigit())
                    .accessibilityLabel(sample.map { "Battery at \(Int($0.soc.rounded())) percent" } ?? "Battery level unavailable")
                Text(sample.map { String(format: "%.2f / %.2f kWh", $0.remainingWh / 1000, $0.ratedWh / 1000) } ?? "— / — kWh")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if model.isOnline, let eta = sample?.estimatedTime(reserveSocPercent: model.settings.reserveSocPercent) {
                    Text(eta).font(.caption.weight(.medium)).foregroundStyle(flowColor)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(sample.map { EnergyCalculator.formatPower(watts: $0.netBatteryW) } ?? "— W")
                    .font(.system(size: 27, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(model.isOnline ? flowColor : .secondary)
                Text(flowTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.quaternary.opacity(0.48), in: RoundedRectangle(cornerRadius: 10))
    }

    private var telemetry: some View {
        let sample = model.sample
        return Grid(alignment: .leading, horizontalSpacing: 7, verticalSpacing: 8) {
            GridRow {
                metric("Grid Power", sample.map { EnergyCalculator.formatPower(watts: $0.ongridW) } ?? "—")
                metric("Backup Load", sample.map { String(format: "%.0f W", $0.backupLoadW) } ?? "—")
                metric("Battery Temp", sample?.batTempC.map { String(format: "%.1f °C", $0) } ?? "—")
            }
            GridRow {
                metric("Mode", sample?.mode ?? "—")
                metric("Wi-Fi Signal", sample?.rssi.map { "\($0) dBm" } ?? "—", detail: sample?.ssid)
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    lastUpdated(sample, now: context.date)
                }
            }
        }
    }

    private func lastUpdated(_ sample: TelemetrySample?, now: Date) -> some View {
        let updated = sample.map {
            now.timeIntervalSince($0.timestamp) < 5 ? "Just now"
                : Self.relativeDateFormatter.localizedString(for: $0.timestamp, relativeTo: now)
        } ?? "—"
        let stale = sample.map { now.timeIntervalSince($0.timestamp) > Double(model.settings.pollIntervalSeconds * 3) } ?? false
        return VStack(alignment: .leading, spacing: 2) {
            metric("Last Updated", updated)
            if stale {
                Label("Stale reading", systemImage: "clock.badge.exclamationmark")
                    .font(.caption2).foregroundStyle(.orange)
            }
            if let sample, sample.chargFlag == false || sample.dischrgFlag == false {
                let alert = sample.chargFlag == false && sample.dischrgFlag == false ? "Charge & discharge off"
                    : sample.chargFlag == false ? "Charge disabled" : "Discharge disabled"
                Label(alert, systemImage: "exclamationmark.triangle")
                    .font(.caption2).foregroundStyle(.orange)
                    .help(alert)
            }
        }
    }

    private func metric(_ label: String, _ value: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.medium).monospacedDigit()).lineLimit(1)
            if let detail, !detail.isEmpty {
                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1).help(detail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }

    private var energyTotals: some View {
        let summary = model.dailySummary
        return VStack(alignment: .leading, spacing: 6) {
            Text("Daily Energy Totals").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            HStack(spacing: 7) {
                metric("Charged", EnergyCalculator.formatEnergy(wh: summary.chargedWh))
                metric("Discharged", EnergyCalculator.formatEnergy(wh: summary.dischargedWh))
                metric("Backup", EnergyCalculator.formatEnergy(wh: summary.backupWh))
            }
        }
        .padding(.top, 1)
    }

    private var statusColor: Color {
        model.isOnline ? flowColor : .secondary
    }

    private var flowTitle: String {
        guard model.isOnline, let flow = model.sample?.flowState else { return "Offline" }
        switch flow {
        case .charging: return "Charging"
        case .discharging: return "Discharging"
        case .upsBypass: return "UPS Bypass"
        case .idle: return "Idle"
        }
    }

    private var flowColor: Color {
        switch model.sample?.flowState {
        case .charging: return .green
        case .discharging: return .red
        case .upsBypass: return .orange
        case .idle, nil: return .secondary
        }
    }
}
