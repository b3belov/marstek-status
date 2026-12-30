import AppKit
import Foundation
import MarstekCore
import Observation
import ServiceManagement

@MainActor @Observable
final class AppViewModel {
    enum Page { case dashboard, settings, diagnostics }

    struct ConnectionEvent: Identifiable {
        let id = UUID()
        let timestamp = Date()
        let message: String
    }

    var page: Page = .dashboard
    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            settings.save()
            settingsDidChange(from: oldValue)
        }
    }
    private(set) var sample: TelemetrySample?
    private(set) var isOnline = false
    private(set) var isPolling = false
    private(set) var pollError: String?
    private(set) var transientPollError: String?
    private(set) var historyError: String?
    private(set) var rawESStatus: String?
    private(set) var rawBatStatus: String?
    private(set) var connectionLog: [ConnectionEvent] = []
    let deviceLog = BluetoothDeviceLog()
    let powerFlowNotifier = PowerFlowNotifier()
    private(set) var selectedDate = Calendar.autoupdatingCurrent.startOfDay(for: Date())
    private(set) var selectedDaySamples: [TelemetrySample] = []
    private(set) var dailySummary = EnergyCalculator.summarize([])
    private(set) var discoveredDevices: [MarstekDeviceInfo] = []
    private(set) var discoveryPort: UInt16?
    private(set) var isDiscovering = false
    private(set) var discoveryMessage: String?
    private(set) var isTestingConnection = false
    private(set) var connectionMessage: String?
    private(set) var connectionSucceeded = false
    private(set) var launchAtLogin = false
    private(set) var launchAtLoginRequiresApproval = false
    private(set) var launchAtLoginMessage: String?

    @ObservationIgnored var statusBarUpdateHandler: (() -> Void)?
    private let transport: any MarstekTransport
    private let history: HistoryStore
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var pollGeneration = 0
    @ObservationIgnored private var lastManualRefresh: ContinuousClock.Instant?
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    @ObservationIgnored private var connectionTask: Task<Void, Never>?
    @ObservationIgnored private var discoveryTask: Task<Void, Never>?
    @ObservationIgnored private var discoveryIsAutomatic = false
    @ObservationIgnored private var lastES: ESStatusResult?
    @ObservationIgnored private var lastBat: BatStatusResult?
    @ObservationIgnored private var lastMode: ESModeResult?
    @ObservationIgnored private var lastWifi: WifiStatusResult?
    @ObservationIgnored private var tick = 0
    @ObservationIgnored private var detailRetryCount = 0
    @ObservationIgnored private var healthTracker = ConnectionHealthTracker(offlineThreshold: 3)
    @ObservationIgnored private var today = Calendar.autoupdatingCurrent.startOfDay(for: Date())
    private var reportedDeviceName: String?

    init(settings: AppSettings = .load(), transport: any MarstekTransport = MarstekUDPClient(),
         history: HistoryStore = HistoryStore()) {
        self.settings = settings
        self.transport = transport
        self.history = history
    }

    var deviceIP: String { settings.deviceIP.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isConfigured: Bool { !deviceIP.isEmpty }
    var deviceName: String {
        let custom = settings.customDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        return reportedDeviceName ?? "Marstek Status"
    }
    var historyDirectory: URL { history.baseDirectory }
    var canStepForward: Bool { !Calendar.autoupdatingCurrent.isDateInToday(selectedDate) }

    func start() {
        updateLaunchAtLoginStatus()
        loadSelectedDay()
        scheduleAutomaticDiscovery()
        restartPolling()
        Task { [weak self, history] in
            do { try await history.pruneOlderThan() }
            catch { self?.historyError = error.localizedDescription }
        }
    }

    func refreshNow(force: Bool = false) {
        if !force {
            let now = ContinuousClock().now
            guard !isPolling, lastManualRefresh.map({ $0.duration(to: now) >= .seconds(2) }) ?? true else { return }
            lastManualRefresh = now
        }
        updateDayIfNeeded()
        if force { scheduleAutomaticDiscovery(replaceAutomatic: true) }
        restartPolling(forceDetails: true)
    }

    func networkDidChange() {
        scheduleAutomaticDiscovery(after: .milliseconds(750), replaceAutomatic: true)
    }

    func resetToToday() {
        selectDay(Calendar.autoupdatingCurrent.startOfDay(for: Date()))
    }

    func stepDay(_ offset: Int) {
        let calendar = Calendar.autoupdatingCurrent
        let currentDay = calendar.startOfDay(for: Date())
        guard let date = calendar.date(byAdding: .day, value: offset, to: selectedDate), date <= currentDay else { return }
        selectDay(date)
    }

    func discoverDevices(port: UInt16? = nil) {
        guard !isDiscovering else { return }
        startDiscovery(port: port ?? settings.udpPort, automatic: false)
    }

    private func scheduleAutomaticDiscovery(after delay: Duration = .zero, retryIfOffline: Bool = false,
                                            replaceAutomatic: Bool = false) {
        guard settings.automaticDiscoveryEnabled,
              discoveryTask == nil || (replaceAutomatic && discoveryIsAutomatic) else { return }
        startDiscovery(port: settings.udpPort, automatic: true, after: delay, retryIfOffline: retryIfOffline)
    }

    private func startDiscovery(port: UInt16, automatic: Bool, after delay: Duration = .zero,
                                retryIfOffline: Bool = false) {
        cancelDiscovery()
        discoveryIsAutomatic = automatic
        discoveryTask = Task { [weak self] in
            if delay > .zero {
                do { try await Task.sleep(for: delay) }
                catch { return }
            }
            guard let self, !Task.isCancelled else { return }
            if retryIfOffline && isOnline {
                discoveryTask = nil
                return
            }
            await scanLAN(port: port)
        }
    }

    private func cancelDiscovery() {
        discoveryTask?.cancel()
        discoveryTask = nil
        isDiscovering = false
    }

    private func scanLAN(port: UInt16) async {
        discoveryPort = port
        isDiscovering = true
        discoveryMessage = nil
        discoveredDevices = []
        do {
            let devices = try await transport.discoverDevices(port: port)
            guard !Task.isCancelled else { return }
            discoveredDevices = devices
            if discoveredDevices.isEmpty { discoveryMessage = "No devices found. Check that Local API is enabled." }
        } catch {
            guard !Task.isCancelled else { return }
            discoveryMessage = error.localizedDescription
        }
        isDiscovering = false
        discoveryTask = nil
        guard settings.automaticDiscoveryEnabled else { return }
        if port == settings.udpPort, !discoveredDevices.isEmpty {
            applyAutomaticDiscovery(port: port)
        }
        if !isOnline { scheduleAutomaticDiscovery(after: .seconds(30), retryIfOffline: true) }
    }

    private func applyAutomaticDiscovery(port: UInt16) {
        let candidates = discoveredDevices.filter { $0.ip?.isEmpty == false }
        let device: MarstekDeviceInfo?
        if let savedMAC = settings.discoveredDeviceMAC {
            device = candidates.first { $0.identityMACs.contains(savedMAC) }
        } else if let current = candidates.first(where: { $0.ip == deviceIP }) {
            device = current
        } else if candidates.count == 1, deviceIP.isEmpty || pollError != nil {
            device = candidates.first
        } else {
            device = nil
        }

        guard let device, let address = device.ip else {
            if !isOnline, !candidates.isEmpty {
                discoveryMessage = settings.discoveredDeviceMAC == nil
                    ? "Select a battery to monitor." : "Waiting to rediscover the saved battery."
            }
            return
        }
        let previousAddress = deviceIP
        selectDevice(device, port: port)
        if previousAddress != address {
            let message = previousAddress.isEmpty ? "Added battery at \(address)." : "Updated battery address to \(address)."
            discoveryMessage = message
            recordConnectionEvent(message)
        }
    }

    func selectDevice(_ device: MarstekDeviceInfo, port: UInt16? = nil) {
        guard let ip = device.ip else { return }
        var updated = settings
        updated.deviceIP = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        if let port { updated.udpPort = port }
        let identities = device.identityMACs
        if updated.discoveredDeviceMAC.map(identities.contains) != true {
            updated.discoveredDeviceMAC = identities.first
        }
        settings = updated
        reportedDeviceName = device.device
    }

    func applyConnection(host: String, port: UInt16, name: String) {
        var updated = settings
        if host != deviceIP { updated.discoveredDeviceMAC = nil }
        updated.deviceIP = host
        updated.udpPort = port
        updated.customDeviceName = name
        settings = updated
    }

    func testConnection(host: String, port: UInt16) {
        connectionTask?.cancel()
        connectionSucceeded = false
        connectionMessage = nil
        guard !host.isEmpty, AppSettings.isValidHost(host), port > 0 else {
            isTestingConnection = false
            connectionMessage = "Enter a valid device host and UDP port."
            return
        }
        isTestingConnection = true
        connectionTask = Task { [weak self, transport] in
            do {
                let (_, raw) = try await transport.getESStatus(ip: host, port: port)
                guard !Task.isCancelled, let self else { return }
                if host == deviceIP, port == settings.udpPort {
                    rememberDevice(from: raw, refreshName: true)
                }
                connectionSucceeded = true
                connectionMessage = "Connected to \(host):\(port)."
                isTestingConnection = false
            } catch {
                guard !Task.isCancelled, let self else { return }
                connectionMessage = error.localizedDescription
                isTestingConnection = false
            }
        }
    }

    func updateLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        launchAtLoginRequiresApproval = status == .requiresApproval
        launchAtLogin = status == .enabled || launchAtLoginRequiresApproval
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginMessage = nil
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            launchAtLoginMessage = "Launch at Login is available from the built MarstekStatus.app."
            return
        }
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
            if service.status == .requiresApproval {
                launchAtLoginMessage = "Allow Marstek Status in System Settings → General → Login Items."
            }
        } catch {
            launchAtLoginMessage = error.localizedDescription
        }
        updateLaunchAtLoginStatus()
    }

    func openHistoryFolder() {
        do {
            try FileManager.default.createDirectory(at: historyDirectory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(historyDirectory)
        } catch {
            historyError = error.localizedDescription
        }
    }

    private func settingsDidChange(from old: AppSettings) {
        let connectionChanged = old.deviceIP != settings.deviceIP || old.udpPort != settings.udpPort
        let discoveryChanged = old.automaticDiscoveryEnabled != settings.automaticDiscoveryEnabled
        if discoveryChanged || connectionChanged {
            cancelDiscovery()
        }
        if connectionChanged {
            connectionTask?.cancel()
            isTestingConnection = false
            connectionSucceeded = false
            connectionMessage = nil
            healthTracker.reset()
            syncConnectionHealth()
            powerFlowNotifier.reset()
            sample = nil
            rawESStatus = nil
            rawBatStatus = nil
            connectionLog = []
            lastES = nil
            lastBat = nil
            lastMode = nil
            lastWifi = nil
            reportedDeviceName = nil
            tick = 0
            detailRetryCount = 0
            restartPolling(delay: .milliseconds(450))
        } else if old.pollIntervalSeconds != settings.pollIntervalSeconds {
            restartPolling()
        }
        if old.invertBatteryPower != settings.invertBatteryPower, let lastES, let sample {
            let updated = PowerMetricsNormalizer.normalize(es: lastES, bat: lastBat, mode: lastMode, wifi: lastWifi,
                                                           settings: settings, timestamp: sample.timestamp)
            self.sample = updated
            powerFlowNotifier.syncBaseline(updated.flowState)
        }
        if old.notifyOnPowerFlowChange != settings.notifyOnPowerFlowChange {
            powerFlowNotifier.setEnabled(settings.notifyOnPowerFlowChange)
        }
        if discoveryChanged || old.udpPort != settings.udpPort || (connectionChanged && deviceIP.isEmpty) {
            scheduleAutomaticDiscovery()
        }
        statusBarUpdateHandler?()
    }

    private func restartPolling(forceDetails: Bool = false, delay: Duration = .zero) {
        pollGeneration += 1
        let generation = pollGeneration
        pollTask?.cancel()
        isPolling = false
        guard isConfigured else { return }
        pollTask = Task { [weak self] in
            let clock = ContinuousClock()
            do {
                if delay > .zero { try await clock.sleep(for: delay) }
                var force = forceDetails
                while !Task.isCancelled {
                    let started = clock.now
                    guard let interval = await self?.poll(generation: generation, forceDetails: force) else { return }
                    force = false
                    try await clock.sleep(until: started.advanced(by: .seconds(interval)))
                }
            } catch is CancellationError {
                return
            } catch {
                guard let self, isCurrentPoll(generation) else { return }
                recordPollFailure(error)
            }
        }
    }

    private func isCurrentPoll(_ generation: Int) -> Bool {
        pollGeneration == generation && !Task.isCancelled
    }

    private func poll(generation: Int, forceDetails: Bool) async -> Int {
        let interval = settings.pollIntervalSeconds
        guard isCurrentPoll(generation) else { return interval }
        updateDayIfNeeded()
        let host = deviceIP
        let port = settings.udpPort
        tick += 1
        let plan = PollScheduler.plan(tick: tick, forceDetails: forceDetails, hasES: lastES != nil,
                                      hasBat: lastBat != nil, hasMode: lastMode != nil, hasWifi: lastWifi != nil,
                                      detailRetryCount: detailRetryCount)
        isPolling = true
        defer { if isCurrentPoll(generation) { isPolling = false } }
        do {
            let (es, raw) = try await transport.getESStatus(ip: host, port: port)
            guard isCurrentPoll(generation) else { return interval }
            let timestamp = Date()
            var battery: (BatStatusResult, String)?
            var mode: (ESModeResult, String)?
            var wifi: (WifiStatusResult, String)?
            if plan.fetchBat {
                battery = try? await transport.getBatStatus(ip: host, port: port)
                guard isCurrentPoll(generation) else { return interval }
            }
            if plan.fetchMode {
                mode = try? await transport.getESMode(ip: host, port: port)
                guard isCurrentPoll(generation) else { return interval }
            }
            if plan.fetchWifi {
                wifi = try? await transport.getWifiStatus(ip: host, port: port)
                guard isCurrentPoll(generation) else { return interval }
            }

            lastES = es
            if let battery { (lastBat, rawBatStatus) = battery }
            if let mode { lastMode = mode.0 }
            if let wifi { lastWifi = wifi.0 }
            if plan.usedDetailRetry {
                detailRetryCount += 1
            } else if lastBat != nil, lastMode != nil {
                detailRetryCount = 0
            }
            rawESStatus = raw
            rememberDevice(from: raw)
            let sample = PowerMetricsNormalizer.normalize(es: es, bat: lastBat, mode: lastMode, wifi: lastWifi,
                                                          settings: settings, timestamp: timestamp)
            self.sample = sample
            if !isOnline || transientPollError != nil {
                recordConnectionEvent("Device responded.")
            }
            healthTracker.recordSuccess()
            syncConnectionHealth()
            powerFlowNotifier.handleSample(sample, deviceName: deviceName, settings: settings)
            statusBarUpdateHandler?()
            guard isCurrentPoll(generation) else { return interval }
            do { try await history.append(sample) }
            catch {
                guard isCurrentPoll(generation) else { return interval }
                historyError = error.localizedDescription
            }
            guard isCurrentPoll(generation) else { return interval }
            if HistoryStore.dayKey(for: sample.timestamp) == HistoryStore.dayKey(for: selectedDate) {
                publishDaySamples(selectedDaySamples + [sample])
            }
        } catch {
            guard isCurrentPoll(generation) else { return interval }
            recordPollFailure(error)
        }
        return interval
    }

    private func recordPollFailure(_ error: any Error) {
        let isFatal = if case .invalidAddress? = error as? MarstekTransportError { true } else { false }
        let message = error.localizedDescription
        let wasOnline = isOnline
        healthTracker.recordFailure(message, hasSample: sample != nil, isFatal: isFatal)
        syncConnectionHealth()
        recordConnectionEvent(wasOnline && !isOnline ? "Device went offline. \(message)" : message)
        statusBarUpdateHandler?()
        if healthTracker.consecutiveFailures == 1 || !isOnline { scheduleAutomaticDiscovery() }
    }

    private func recordConnectionEvent(_ message: String) {
        connectionLog.insert(ConnectionEvent(message: message), at: 0)
        if connectionLog.count > 50 { connectionLog.removeLast() }
    }

    private func syncConnectionHealth() {
        isOnline = healthTracker.isOnline
        pollError = healthTracker.offlineError
        transientPollError = healthTracker.transientError
    }

    private func rememberDevice(from raw: String, refreshName: Bool = false) {
        let needsName = refreshName || reportedDeviceName == nil
        let needsIdentity = settings.automaticDiscoveryEnabled && settings.discoveredDeviceMAC == nil
        guard needsName || needsIdentity,
              let source = (try? JSONDecoder().decode(RPCResponse<ESStatusResult>.self, from: Data(raw.utf8)))?.src else { return }
        if needsName, let name = source.split(separator: "-", maxSplits: 1).first {
            reportedDeviceName = String(name)
        }
        if needsIdentity, let mac = MarstekDeviceInfo(src: source).identityMACs.first {
            settings.discoveredDeviceMAC = mac
        }
    }

    private func updateDayIfNeeded() {
        let newDay = Calendar.autoupdatingCurrent.startOfDay(for: Date())
        guard newDay != today else { return }
        let followToday = selectedDate == today
        today = newDay
        if followToday { selectDay(newDay) }
    }

    private func selectDay(_ date: Date) {
        selectedDate = date
        publishDaySamples([])
        loadSelectedDay()
    }

    private func loadSelectedDay() {
        historyTask?.cancel()
        let dayKey = HistoryStore.dayKey(for: selectedDate)
        historyTask = Task { [weak self, history] in
            do {
                let records = try await history.loadSamples(for: dayKey)
                guard !Task.isCancelled, let self, HistoryStore.dayKey(for: self.selectedDate) == dayKey else { return }
                publishDaySamples(records + selectedDaySamples)
            } catch {
                guard !Task.isCancelled, let self, HistoryStore.dayKey(for: self.selectedDate) == dayKey else { return }
                historyError = error.localizedDescription
            }
        }
    }

    private func publishDaySamples(_ samples: [TelemetrySample]) {
        var byTimestamp: [Date: TelemetrySample] = [:]
        for sample in samples { byTimestamp[sample.timestamp] = sample }
        selectedDaySamples = byTimestamp.values.sorted { $0.timestamp < $1.timestamp }
        dailySummary = EnergyCalculator.summarize(selectedDaySamples)
    }
}
