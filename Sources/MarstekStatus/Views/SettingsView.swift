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
                }
                .padding(15)
            }
            Divider()
            SettingsFooter()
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
            statusBarPreferences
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
            Toggle("Show battery temp in status bar", isOn: $model.settings.showBatteryTempInStatusBar)
            if model.settings.statusBarBatteryStyle == .hidden && !model.settings.showPowerInStatusBar
                && !model.settings.showBatteryTempInStatusBar {
                Text("A compact fallback icon remains visible in the menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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

private struct SettingsFooter: View {
    private let appVersion = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        .map { "v\($0)" } ?? "Dev"

    var body: some View {
        HStack(spacing: 12) {
            Text(appVersion)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Button {
                NSWorkspace.shared.open(URL(string: "https://github.com/b3belov/marstek-status")!)
            } label: {
                HStack(spacing: 4) {
                    GitHubIcon()
                        .frame(width: 13, height: 13)
                        .accessibilityHidden(true)
                    Text("GitHub").font(.caption)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Open b3belov/marstek-status on GitHub")
            Spacer()
            Button("Quit", role: .destructive) { NSApp.terminate(nil) }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 9)
    }
}

// GitHub Octicons mark-github-16, Copyright (c) 2026 GitHub Inc., MIT.
// https://github.com/primer/octicons/blob/main/LICENSE
private struct GitHubIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height)
        let scale = size / 16
        let origin = CGPoint(x: rect.midX - size / 2, y: rect.midY - size / 2)
        var path = Path()

        func point(_ coordinates: (CGFloat, CGFloat)) -> CGPoint {
            CGPoint(x: origin.x + coordinates.0 * scale, y: origin.y + coordinates.1 * scale)
        }

        func curve(to end: (CGFloat, CGFloat), control1: (CGFloat, CGFloat), control2: (CGFloat, CGFloat)) {
            path.addCurve(to: point(end), control1: point(control1), control2: point(control2))
        }

        path.move(to: point((6.766, 11.328)))
        curve(to: (3.25, 7.672), control1: (4.703, 11.078), control2: (3.25, 9.594))
        curve(to: (4, 5.484), control1: (3.25, 6.891), control2: (3.531, 6.047))
        curve(to: (4.063, 3.422), control1: (3.797, 4.969), control2: (3.828, 3.875))
        curve(to: (6.031, 4.125), control1: (4.688, 3.344), control2: (5.531, 3.672))
        curve(to: (8.016, 3.844), control1: (6.625, 3.938), control2: (7.25, 3.844))
        curve(to: (9.969, 4.109), control1: (8.781, 3.844), control2: (9.406, 3.938))
        curve(to: (11.938, 3.422), control1: (10.453, 3.672), control2: (11.313, 3.344))
        curve(to: (11.984, 5.469), control1: (12.156, 3.844), control2: (12.188, 4.937))
        curve(to: (12.75, 7.672), control1: (12.484, 6.062), control2: (12.75, 6.859))
        curve(to: (9.203, 11.312), control1: (12.75, 9.594), control2: (11.297, 11.047))
        curve(to: (10.093, 13.266), control1: (9.734, 11.656), control2: (10.093, 12.406))
        path.addLine(to: point((10.093, 14.891)))
        curve(to: (10.953, 15.438), control1: (10.093, 15.359), control2: (10.484, 15.625))
        curve(to: (16, 8.03), control1: (13.781, 14.359), control2: (16, 11.53))
        curve(to: (7.984, 0), control1: (16, 3.61), control2: (12.406, 0))
        curve(to: (0, 8.031), control1: (3.563, 0), control2: (0, 3.61))
        curve(to: (5.172, 15.453), control1: (-0.009, 11.347), control2: (2.058, 14.314))
        curve(to: (6, 14.906), control1: (5.594, 15.609), control2: (6, 15.328))
        path.addLine(to: point((6, 13.656)))
        curve(to: (5.25, 13.812), control1: (5.781, 13.75), control2: (5.5, 13.812))
        curve(to: (3.172, 12.203), control1: (4.219, 13.812), control2: (3.61, 13.25))
        curve(to: (2.453, 11.484), control1: (3, 11.781), control2: (2.812, 11.531))
        curve(to: (2.203, 11.297), control1: (2.266, 11.469), control2: (2.203, 11.391))
        curve(to: (2.828, 10.969), control1: (2.203, 11.109), control2: (2.516, 10.969))
        curve(to: (4.078, 11.829), control1: (3.281, 10.969), control2: (3.672, 11.25))
        curve(to: (5.109, 12.484), control1: (4.391, 12.281), control2: (4.718, 12.484))
        curve(to: (6.109, 11.984), control1: (5.5, 12.484), control2: (5.75, 12.344))
        curve(to: (6.766, 11.328), control1: (6.375, 11.719), control2: (6.579, 11.484))
        path.closeSubpath()
        return path
    }
}
