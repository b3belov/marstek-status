import AppKit
import SwiftUI

struct DiagnosticsView: View {
    let model: AppViewModel
    @ViewState private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PopoverPageHeader(title: "Diagnostics") {
                model.deviceLog.cancel()
                model.page = .dashboard
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    BluetoothDeviceLogView(reader: model.deviceLog)
                    Divider()
                    responses
                    Divider()
                    history
                    Divider()
                    connectionLog
                }
                .padding(15)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: PopoverRootView.maxSubpageBodyHeight)
        }
        .accessibilityIdentifier("Diagnostics")
    }

    private var responses: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let error = model.pollError ?? model.transientPollError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            diagnosticJSON("ES.GetStatus", json: model.rawESStatus)
            diagnosticJSON("Bat.GetStatus", json: model.rawBatStatus)
            Button(copied ? "Copied" : "Copy JSON") { copyJSON() }
                .disabled(model.rawESStatus == nil && model.rawBatStatus == nil)
        }
        .onChange(of: model.rawESStatus) { copied = false }
        .onChange(of: model.rawBatStatus) { copied = false }
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("History Folder").font(.caption.weight(.semibold))
            Text(model.historyDirectory.path)
                .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            Button("Open History Folder") { model.openHistoryFolder() }
            if let error = model.historyError { Text(error).font(.caption).foregroundStyle(.orange) }
        }
    }

    private var connectionLog: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Connection Log").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("Recent connection events recorded by this app since launch or a device change.")
                .font(.caption).foregroundStyle(.secondary)
            if model.connectionLog.isEmpty {
                Text("No connection events recorded yet.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(model.connectionLog) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    Text(entry.timestamp, format: .dateTime.month(.abbreviated).day().hour().minute().second())
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    Text(entry.message).font(.caption).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
        }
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

private struct BluetoothDeviceLogView: View {
    let reader: BluetoothDeviceLog

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Device Event Log").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text("Read the event log from a nearby Venus E 3.0 over Bluetooth.")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 7) {
                switch reader.phase {
                case .idle:
                    Button(reader.log == nil ? "Find Bluetooth Devices" : "Read Again") { reader.findDevices() }
                case .scanning, .reading:
                    ProgressView().controlSize(.mini)
                    Text(reader.phase == .scanning ? "Searching nearby…" : "Reading event log…")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Cancel") { reader.cancel() }
                case .choosing:
                    Text("Select a battery to read its log.").font(.caption).foregroundStyle(.secondary)
                    Button("Cancel") { reader.cancel() }
                }
            }
            ForEach(reader.devices) { device in
                Button { reader.readLog(from: device) } label: {
                    HStack {
                        Label(device.name, systemImage: "battery.75percent")
                        Spacer(minLength: 6)
                        if let signal = device.signal {
                            Text("\(signal) dBm").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if let error = reader.errorMessage {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let log = reader.log {
                Text(log.deviceName).font(.caption.weight(.medium))
                if log.entries.isEmpty {
                    Text("The battery's event log is empty.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(log.entries) { entry in
                    HStack {
                        Text(entry.timestamp)
                        Spacer()
                        Text("Flag \(String(format: "0x%02X", Int(entry.flag)))").foregroundStyle(.secondary)
                    }
                    .font(.caption.monospacedDigit())
                    .textSelection(.enabled)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
