import Foundation
import MarstekCore
import Observation
import UserNotifications

@MainActor @Observable
final class PowerFlowNotifier {
    nonisolated static let notificationFlowStateKey = "powerFlowState"

    private(set) var authorizationMessage: String?
    private(set) var needsSystemSettingsApproval = false

    @ObservationIgnored private var lastFlowState: PowerFlowState?
    @ObservationIgnored private var authorizationTask: Task<Void, Never>?

    private var supportsUserNotifications: Bool {
        Bundle.main.bundleURL.pathExtension == "app"
    }

    func reset() {
        lastFlowState = nil
    }

    func syncBaseline(_ flowState: PowerFlowState?) {
        lastFlowState = flowState
    }

    func handleSample(_ sample: TelemetrySample, deviceName: String, settings: AppSettings) {
        let previous = lastFlowState
        lastFlowState = sample.flowState
        guard settings.notifyOnPowerFlowChange,
              let previous,
              previous != sample.flowState,
              sample.flowState == .charging || sample.flowState == .discharging else { return }
        postNotification(for: sample, deviceName: deviceName, settings: settings)
    }

    func setEnabled(_ enabled: Bool) {
        authorizationTask?.cancel()
        authorizationTask = nil
        guard enabled else {
            authorizationMessage = nil
            needsSystemSettingsApproval = false
            return
        }
        guard supportsUserNotifications else {
            authorizationMessage = "Notifications are available from the built MarstekStatus.app."
            needsSystemSettingsApproval = false
            return
        }
        authorizationTask = Task { [weak self] in
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            guard !Task.isCancelled, let self else { return }
            switch status {
            case .notDetermined:
                do {
                    let granted = try await center.requestAuthorization(options: [.alert, .sound])
                    guard !Task.isCancelled else { return }
                    applyAuthorization(granted: granted)
                } catch {
                    guard !Task.isCancelled else { return }
                    authorizationMessage = error.localizedDescription
                    needsSystemSettingsApproval = false
                }
            case .denied:
                applyAuthorization(granted: false)
            case .authorized, .provisional, .ephemeral:
                applyAuthorization(granted: true)
            @unknown default:
                applyAuthorization(granted: true)
            }
        }
    }

    func refreshAuthorizationStatus(enabled: Bool) {
        authorizationTask?.cancel()
        authorizationTask = nil
        guard enabled else {
            authorizationMessage = nil
            needsSystemSettingsApproval = false
            return
        }
        guard supportsUserNotifications else {
            authorizationMessage = "Notifications are available from the built MarstekStatus.app."
            needsSystemSettingsApproval = false
            return
        }
        authorizationTask = Task { [weak self] in
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            guard !Task.isCancelled, let self else { return }
            applyAuthorization(granted: status != .denied)
        }
    }

    private func applyAuthorization(granted: Bool) {
        if granted {
            authorizationMessage = nil
            needsSystemSettingsApproval = false
        } else {
            authorizationMessage = "Allow notifications in System Settings → Notifications → Marstek Status."
            needsSystemSettingsApproval = true
        }
    }

    private func postNotification(for sample: TelemetrySample, deviceName: String, settings: AppSettings) {
        guard supportsUserNotifications else { return }
        let flowState = sample.flowState
        let title = flowState == .charging ? "Charging Started" : "Discharging Started"
        let subtitle = deviceName == "Marstek Status" ? "" : deviceName
        var details = [
            "\(Int(sample.soc.rounded()))%",
            EnergyCalculator.formatPower(watts: sample.netBatteryW, alwaysWatts: settings.alwaysShowWattsInStatusBar)
        ]
        if let eta = sample.estimatedTime(reserveSocPercent: settings.reserveSocPercent) {
            details.append(eta)
        }
        let body = details.joined(separator: " · ")
        let identifier = "marstek-power-flow-\(flowState.rawValue)-\(Int(sample.timestamp.timeIntervalSince1970))"

        Task { [weak self] in
            let center = UNUserNotificationCenter.current()
            let status = await center.notificationSettings().authorizationStatus
            let authorized: Bool
            switch status {
            case .notDetermined:
                authorized = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            case .authorized, .provisional, .ephemeral:
                authorized = true
            case .denied:
                authorized = false
            @unknown default:
                authorized = true
            }
            guard authorized else {
                self?.applyAuthorization(granted: false)
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            if !subtitle.isEmpty { content.subtitle = subtitle }
            content.body = body
            content.sound = .default
            content.userInfo = [Self.notificationFlowStateKey: flowState.rawValue]
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
            try? await center.add(request)
        }
    }
}
