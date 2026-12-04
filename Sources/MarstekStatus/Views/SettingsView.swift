import AppKit
import MarstekCore
import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppViewModel
    @ViewState private var ipText = ""
    @ViewState private var portText = ""
    @ViewState private var customNameText = ""
    @ViewState private var diagnosticsExpanded = false
    @ViewState private var copied = false

    private var validPort: UInt16? { AppSettings.parsePort(portText) }
    private var validHost: Bool { AppSettings.isValidHost(ipText) }
    private var hasDraftChanges: Bool {
        ipText != model.settings.deviceIP || portText != String(model.settings.udpPort)
            || customNameText != model.settings.customDeviceName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    applyDrafts()
                    model.page = .dashboard
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                Text("Settings").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
            }
            .padding(15)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    discovery
                    Divider()
                    connection
                    Divider()
                    preferences
                    Divider()
                    diagnostics
                    Button("Quit Marstek Status", role: .destructive) { NSApp.terminate(nil) }
                }
                .padding(15)
            }
        }
        .onAppear {
            ipText = model.settings.deviceIP
            portText = String(model.settings.udpPort)
            customNameText = model.settings.customDeviceName
            model.updateLaunchAtLoginStatus()
        }
        .onChange(of: model.settings) { old, new in
            if old.deviceIP != new.deviceIP { ipText = new.deviceIP }
            if old.udpPort != new.udpPort { portText = String(new.udpPort) }
            if old.customDeviceName != new.customDeviceName { customNameText = new.customDeviceName }
        }
        .onDisappear { applyDrafts() }
        .accessibilityIdentifier("Settings")
    }

    private func applyDrafts() {
        guard hasDraftChanges, validHost, let validPort else { return }
        var updated = model.settings
        updated.deviceIP = ipText.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.udpPort = validPort
        updated.customDeviceName = customNameText.trimmingCharacters(in: .whitespacesAndNewlines)
        model.settings = updated
        ipText = updated.deviceIP
        portText = String(updated.udpPort)
        customNameText = updated.customDeviceName
    }

    private var discovery: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 7) {
                Button {
                    let port = validPort ?? model.settings.udpPort
                    Task { await model.discoverDevices(port: port) }
                } label: {
                    Label("LAN Auto-Discover", systemImage: "antenna.radiowaves.left.and.right")
                }
                .disabled(model.isDiscovering)
                if model.isDiscovering { ProgressView().controlSize(.small) }
            }
            if let message = model.discoveryMessage {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.discoveredDevices) { device in
                Button {
                    model.selectDevice(device, port: model.discoveryPort)
                    ipText = model.settings.deviceIP
                    portText = String(model.settings.udpPort)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.device ?? "Marstek device").fontWeight(.medium)
                            Text(device.ip ?? "Address unavailable").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if device.ip == model.deviceIP, model.discoveryPort == model.settings.udpPort,
                           !model.settings.demoModeEnabled {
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
                        model.testConnection(host: ipText, port: validPort)
                    }
                    .disabled(model.isTestingConnection || ipText.isEmpty || !validHost || validPort == nil)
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
            Toggle("Always show Watts in status bar", isOn: $model.settings.alwaysShowWattsInStatusBar)
            VStack(alignment: .leading, spacing: 3) {
                Toggle("Invert battery power sign", isOn: $model.settings.invertBatteryPower)
                Text("Flip bat_power sign if your firmware reports opposite polarity.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Demo Mode", isOn: $model.settings.demoModeEnabled)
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

    private var diagnostics: some View {
        DisclosureGroup("Diagnostics", isExpanded: $diagnosticsExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                if let transient = model.transientPollError, !transient.isEmpty, model.isOnline {
                    Text("Last transient timeout: \(transient)").font(.caption).foregroundStyle(.secondary)
                }
                diagnosticJSON("ES.GetStatus", json: model.rawESStatus)
                diagnosticJSON("Bat.GetStatus", json: model.rawBatStatus)
                Button(copied ? "Copied" : "Copy JSON") { copyJSON() }
                    .disabled(model.rawESStatus == nil && model.rawBatStatus == nil)
                Text("History Folder").font(.caption.weight(.semibold))
                Text(model.historyDirectory.path)
                    .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                Button("Open History Folder") { model.openHistoryFolder() }
                if let error = model.historyError { Text(error).font(.caption).foregroundStyle(.orange) }
            }
            .padding(.top, 8)
        }
        .onChange(of: model.rawESStatus) { copied = false }
    }

    private func diagnosticJSON(_ title: String, json: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold))
            ScrollView([.horizontal, .vertical]) {
                Text(json ?? "No response recorded")
                    .font(.system(.caption2, design: .monospaced))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: json == nil ? 30 : 78)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 5))
        }
    }

    private func copyJSON() {
        let responses = [("ES.GetStatus", model.rawESStatus), ("Bat.GetStatus", model.rawBatStatus)]
        let combined = Dictionary(uniqueKeysWithValues: responses.compactMap { method, raw -> (String, Any)? in
            guard let raw, let value = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) else { return nil }
            return (method, value)
        })
        guard let data = try? JSONSerialization.data(withJSONObject: combined, options: [.prettyPrinted, .sortedKeys]) else { return }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(String(decoding: data, as: UTF8.self), forType: .string)
    }
}
