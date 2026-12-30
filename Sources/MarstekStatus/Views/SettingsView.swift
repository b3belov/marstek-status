import AppKit
import MarstekCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppViewModel
    @ViewState private var ipText = ""
    @ViewState private var portText = ""
    @ViewState private var customNameText = ""
    @ViewState private var savedSettings = AppSettings()

    private var draftHost: String { ipText == savedSettings.deviceIP ? model.deviceIP : ipText }
    private var draftPort: String { portText == String(savedSettings.udpPort) ? String(model.settings.udpPort) : portText }
    private var validPort: UInt16? { AppSettings.parsePort(draftPort) }
    private var validHost: Bool { AppSettings.isValidHost(draftHost) }
    private var hasDraftChanges: Bool {
        ipText != savedSettings.deviceIP || portText != String(savedSettings.udpPort)
            || customNameText != savedSettings.customDeviceName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PopoverPageHeader(title: "Settings") {
                applyDrafts()
                model.page = .dashboard
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    discovery
                    Divider()
                    connection
                    Divider()
                    preferences
                }
                .padding(15)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: PopoverRootView.maxSubpageBodyHeight)
        }
        .onAppear {
            syncDrafts(to: model.settings)
            model.updateLaunchAtLoginStatus()
            model.powerFlowNotifier.refreshAuthorizationStatus(enabled: model.settings.notifyOnPowerFlowChange)
        }
        .onChange(of: model.settings) { _, new in
            syncDrafts(to: new, preserveEdits: true)
        }
        .onDisappear { applyDrafts() }
        .accessibilityIdentifier("Settings")
    }

    private func applyDrafts() {
        guard hasDraftChanges, validHost, let validPort else { return }
        let name = customNameText == savedSettings.customDeviceName ? model.settings.customDeviceName : customNameText
        model.applyConnection(host: draftHost.trimmingCharacters(in: .whitespacesAndNewlines), port: validPort,
                              name: name.trimmingCharacters(in: .whitespacesAndNewlines))
        syncDrafts(to: model.settings)
    }

    private func syncDrafts(to settings: AppSettings, preserveEdits: Bool = false) {
        if !preserveEdits || ipText == savedSettings.deviceIP { ipText = settings.deviceIP }
        if !preserveEdits || portText == String(savedSettings.udpPort) { portText = String(settings.udpPort) }
        if !preserveEdits || customNameText == savedSettings.customDeviceName { customNameText = settings.customDeviceName }
        savedSettings = settings
    }

    private var discovery: some View {
        VStack(alignment: .leading, spacing: 7) {
            Toggle("Automatic Discovery", isOn: Binding(get: { model.settings.automaticDiscoveryEnabled }, set: { enabled in
                if enabled { applyDrafts() }
                model.settings.automaticDiscoveryEnabled = enabled
            }))
            Text("Finds a battery on the LAN and follows it when its IP address changes.")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 7) {
                Button {
                    model.discoverDevices(port: validPort)
                } label: {
                    Label("Scan LAN", systemImage: "antenna.radiowaves.left.and.right")
                }
                .disabled(model.isDiscovering)
                if model.isDiscovering { ProgressView().controlSize(.small) }
            }
            if let message = model.discoveryMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.discoveredDevices, id: \.ip) { device in
                Button {
                    model.selectDevice(device, port: model.discoveryPort)
                    ipText = model.settings.deviceIP
                    portText = String(model.settings.udpPort)
                    syncDrafts(to: model.settings, preserveEdits: true)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.device ?? "Marstek device").fontWeight(.medium)
                            Text(device.ip ?? "Address unavailable").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if device.ip == model.deviceIP, model.discoveryPort == model.settings.udpPort {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                                .accessibilityLabel("Selected")
                        }
                    }
                    .padding(7)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(device.ip == nil)
            }
        }
    }

    private var connection: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
            GridRow {
                Text("Device Host")
                TextField("Device Host", text: $ipText, prompt: Text("192.168.1.100"))
                    .labelsHidden()
            }
            if !validHost {
                GridRow {
                    Color.clear.frame(width: 0, height: 0)
                    Text("Enter a valid IPv4 address or hostname.").font(.caption).foregroundStyle(.orange)
                }
            }
            GridRow {
                Text("UDP Port")
                TextField("UDP Port", text: $portText, prompt: Text("30000"))
                    .labelsHidden()
            }
            if validPort == nil {
                GridRow {
                    Color.clear.frame(width: 0, height: 0)
                    Text("Enter a port from 1 to 65535.").font(.caption).foregroundStyle(.orange)
                }
            }
            GridRow {
                Text("Device Name")
                TextField("Device Name", text: $customNameText, prompt: Text("Optional"))
                    .labelsHidden()
            }
            GridRow {
                Color.clear.frame(width: 0, height: 0)
                HStack(spacing: 7) {
                    Button("Apply") { applyDrafts() }
                        .disabled(!hasDraftChanges || !validHost || validPort == nil)
                    Button("Test Connection") {
                        guard let validPort else { return }
                        model.testConnection(host: draftHost, port: validPort)
                    }
                    .disabled(model.isTestingConnection || draftHost.isEmpty || !validHost || validPort == nil)
                    if model.isTestingConnection { ProgressView().controlSize(.mini) }
                }
            }
            if validHost, validPort != nil, let message = model.connectionMessage {
                GridRow {
                    Color.clear.frame(width: 0, height: 0)
                    Label(message, systemImage: model.connectionSucceeded ? "checkmark.circle" : "exclamationmark.circle")
                        .font(.caption)
                        .foregroundStyle(model.connectionSucceeded ? .green : .orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textFieldStyle(.roundedBorder)
        .onSubmit { applyDrafts() }
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker("Poll Interval", selection: $model.settings.pollIntervalSeconds) {
                ForEach([10, 15, 30, 60], id: \.self) { seconds in Text("\(seconds)s").tag(seconds) }
            }
            .pickerStyle(.segmented)
            Stepper("Reserve SOC \(model.settings.reserveSocPercent)%", value: $model.settings.reserveSocPercent, in: 0...50)
            statusBarPreferences
            VStack(alignment: .leading, spacing: 3) {
                Toggle("Invert battery power sign", isOn: $model.settings.invertBatteryPower)
                Text("Flip bat_power sign if your firmware reports opposite polarity.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 3) {
                Toggle("Notify on charging or discharging", isOn: $model.settings.notifyOnPowerFlowChange)
                Text("Send a macOS notification when charging or discharging starts.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let message = model.powerFlowNotifier.authorizationMessage {
                Text(message).foregroundStyle(.secondary).font(.caption)
            }
            if model.powerFlowNotifier.needsSystemSettingsApproval {
                Button("Open Notification Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                }
            }
            Toggle("Launch at Login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            if let message = model.launchAtLoginMessage {
                Text(message).foregroundStyle(.secondary).font(.caption)
            }
            if model.launchAtLoginRequiresApproval {
                Button("Open Login Items") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!)
                }
            }
        }
    }

    private var statusBarPreferences: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Status Bar").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Picker("Battery", selection: $model.settings.statusBarBatteryStyle) {
                Text("Icon").tag(StatusBarBatteryStyle.icon)
                Text("Text").tag(StatusBarBatteryStyle.text)
                Text("Hidden").tag(StatusBarBatteryStyle.hidden)
            }
            .pickerStyle(.segmented)
            Toggle("Show load in status bar", isOn: $model.settings.showPowerInStatusBar)
            Toggle("Always show Watts in status bar", isOn: $model.settings.alwaysShowWattsInStatusBar)
                .disabled(!model.settings.showPowerInStatusBar)
            wattsInfo
            Toggle("Show battery temp in status bar", isOn: $model.settings.showBatteryTempInStatusBar)
            if model.settings.statusBarBatteryStyle == .hidden && !model.settings.showPowerInStatusBar
                && !model.settings.showBatteryTempInStatusBar {
                Text("A compact fallback icon remains visible in the menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var wattsInfo: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "info.circle")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text("Keep power in watts, such as +2100W. With this off, readings of 1,000 W or more in either direction use kW, such as +2.1kW.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
    }
}
