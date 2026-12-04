import AppKit
import Foundation
import MarstekCore
import Observation
import ServiceManagement

@MainActor @Observable
final class AppViewModel {
    enum Page { case dashboard, settings }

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
    private let liveTransport: any MarstekTransport
    private let demoTransport: DemoMarstekTransport
    private let history: HistoryStore
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var pollGeneration = 0
    @ObservationIgnored private var lastManualRefresh: ContinuousClock.Instant?
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    @ObservationIgnored private var connectionTask: Task<Void, Never>?
    @ObservationIgnored private var lastES: ESStatusResult?
    @ObservationIgnored private var lastBat: BatStatusResult?
    @ObservationIgnored private var lastMode: ESModeResult?
    @ObservationIgnored private var lastWifi: WifiStatusResult?
    @ObservationIgnored private var tick = 0
    @ObservationIgnored private var detailRetryCount = 0
    @ObservationIgnored private var healthTracker = ConnectionHealthTracker(offlineThreshold: 3)
    @ObservationIgnored private var today = Calendar.autoupdatingCurrent.startOfDay(for: Date())
    private var reportedDeviceName: String?

    init(settings: AppSettings = .load(), liveTransport: any MarstekTransport = MarstekUDPClient(),
         demoTransport: DemoMarstekTransport = DemoMarstekTransport(), history: HistoryStore = HistoryStore()) {
        self.settings = settings
        self.liveTransport = liveTransport
        self.demoTransport = demoTransport
        self.history = history
    }

    var deviceIP: String { settings.deviceIP.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isConfigured: Bool { !deviceIP.isEmpty || settings.demoModeEnabled }
    var deviceName: String {
        let custom = settings.customDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        if settings.demoModeEnabled { return "Marstek Venus E" }
        return reportedDeviceName ?? "Marstek Status"
    }
    var historyDirectory: URL { history.baseDirectory }
    var canStepForward: Bool { !Calendar.autoupdatingCurrent.isDateInToday(selectedDate) }
    var canStepBack: Bool {
        !settings.demoModeEnabled || Calendar.autoupdatingCurrent.isDateInToday(selectedDate)
    }

    func start() {
        updateLaunchAtLoginStatus()
        loadSelectedDay()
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
        restartPolling(forceDetails: true)
    }

    func resetToToday() {
        selectDay(Calendar.autoupdatingCurrent.startOfDay(for: Date()))
    }

    func stepDay(_ offset: Int) {
        let calendar = Calendar.autoupdatingCurrent
        let currentDay = calendar.startOfDay(for: Date())
        guard let date = calendar.date(byAdding: .day, value: offset, to: selectedDate), date <= currentDay else { return }
        if settings.demoModeEnabled, let yesterday = calendar.date(byAdding: .day, value: -1, to: currentDay), date < yesterday {
            return
        }
        selectDay(date)
    }

    func discoverDevices(port: UInt16? = nil) async {
        guard !isDiscovering else { return }
        let port = port ?? settings.udpPort
        discoveryPort = port
        isDiscovering = true
        discoveryMessage = nil
        discoveredDevices = []
        defer { isDiscovering = false }
        do {
            discoveredDevices = try await liveTransport.discoverDevices(port: port)
            if discoveredDevices.isEmpty { discoveryMessage = "No devices found. Check that Local API is enabled." }
        } catch {
            discoveryMessage = error.localizedDescription
        }
    }

    func selectDevice(_ device: MarstekDeviceInfo, port: UInt16? = nil) {
        guard let ip = device.ip else { return }
        var updated = settings
        updated.deviceIP = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        if let port { updated.udpPort = port }
        updated.demoModeEnabled = false
        settings = updated
        reportedDeviceName = device.device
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
        connectionTask = Task { [weak self, liveTransport] in
            do {
                let (_, raw) = try await liveTransport.getESStatus(ip: host, port: port)
                guard !Task.isCancelled, let self else { return }
                if !settings.demoModeEnabled, host == deviceIP, port == settings.udpPort {
                    reportedDeviceName = deviceName(from: raw) ?? reportedDeviceName
                }
                connectionSucceeded = true
                let demoHint = settings.demoModeEnabled ? " Turn off Demo Mode to view live telemetry." : ""
                connectionMessage = "Connected to \(host):\(port).\(demoHint)"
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
        let demoChanged = old.demoModeEnabled != settings.demoModeEnabled
        let connectionChanged = old.deviceIP != settings.deviceIP || old.udpPort != settings.udpPort
        if connectionChanged {
            connectionTask?.cancel()
            isTestingConnection = false
            connectionSucceeded = false
            connectionMessage = nil
        }
        if demoChanged || connectionChanged {
            healthTracker.reset()
            syncConnectionHealth()
        }
        if demoChanged || (connectionChanged && !settings.demoModeEnabled) {
            sample = nil
            rawESStatus = nil
            rawBatStatus = nil
            lastES = nil
            lastBat = nil
            lastMode = nil
            lastWifi = nil
            reportedDeviceName = nil
            tick = 0
            detailRetryCount = 0
            if demoChanged { resetToToday() }
            restartPolling(delay: demoChanged ? .zero : .milliseconds(450))
        } else if connectionChanged || old.pollIntervalSeconds != settings.pollIntervalSeconds {
            restartPolling()
        }
        if old.invertBatteryPower != settings.invertBatteryPower {
            if let lastES, let sample {
                self.sample = PowerMetricsNormalizer.normalize(es: lastES, bat: lastBat, mode: lastMode, wifi: lastWifi,
                                                               settings: settings, timestamp: sample.timestamp)
            }
            if settings.demoModeEnabled { loadSelectedDay(replaceExisting: true) }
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
        let demo = settings.demoModeEnabled
        let transport: any MarstekTransport = demo ? demoTransport : liveTransport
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
            if !demo, reportedDeviceName == nil { reportedDeviceName = deviceName(from: raw) }
            let sample = PowerMetricsNormalizer.normalize(es: es, bat: lastBat, mode: lastMode, wifi: lastWifi,
                                                          settings: settings, timestamp: timestamp)
            self.sample = sample
            healthTracker.recordSuccess()
            syncConnectionHealth()
            statusBarUpdateHandler?()
            if !demo {
                guard isCurrentPoll(generation) else { return interval }
                do { try await history.append(sample) }
                catch {
                    guard isCurrentPoll(generation) else { return interval }
                    historyError = error.localizedDescription
                }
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
        healthTracker.recordFailure(error.localizedDescription, hasSample: sample != nil, isFatal: isFatal)
        syncConnectionHealth()
        statusBarUpdateHandler?()
    }

    private func syncConnectionHealth() {
        isOnline = healthTracker.isOnline
        pollError = healthTracker.offlineError
        transientPollError = healthTracker.transientError
    }

    private func deviceName(from raw: String) -> String? {
        guard let response = try? JSONDecoder().decode(RPCResponse<ESStatusResult>.self, from: Data(raw.utf8)),
              let name = response.src?.split(separator: "-", maxSplits: 1).first else { return nil }
        return String(name)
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
        loadSelectedDay(replaceExisting: true)
    }

    private func loadSelectedDay(replaceExisting: Bool = false) {
        historyTask?.cancel()
        let date = selectedDate
        let settings = settings
        let dayKey = HistoryStore.dayKey(for: date)
        historyTask = Task { [weak self, history, demoTransport] in
            do {
                let records = settings.demoModeEnabled
                    ? await demoTransport.timeline(for: date, settings: settings)
                    : try await history.loadSamples(for: dayKey)
                guard !Task.isCancelled, let self,
                      HistoryStore.dayKey(for: self.selectedDate) == dayKey,
                      self.settings.demoModeEnabled == settings.demoModeEnabled else { return }
                publishDaySamples(replaceExisting ? records : selectedDaySamples + records)
            } catch {
                guard !Task.isCancelled, let self,
                      HistoryStore.dayKey(for: self.selectedDate) == dayKey,
                      self.settings.demoModeEnabled == settings.demoModeEnabled else { return }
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
