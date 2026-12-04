import AppKit
import Observation
import UserNotifications

@MainActor @Observable
final class ReleaseUpdates: NSObject, UNUserNotificationCenterDelegate {
    struct Release: Decodable {
        let tag: String

        private enum CodingKeys: String, CodingKey {
            case tag = "tag_name"
        }

        var version: String { tag.hasPrefix("v") ? String(tag.dropFirst()) : tag }

        func isNewer(than installedVersion: String) -> Bool {
            let installedBase = String(installedVersion.prefix { $0 != "-" })
            switch version.compare(installedBase, options: .numeric) {
            case .orderedDescending: return true
            case .orderedSame: return installedBase != installedVersion
            case .orderedAscending: return false
            }
        }
    }

    static let repositoryURL = URL(string: "https://github.com/b3belov/marstek-status")!
    private static let latestReleaseURL = URL(string: "https://api.github.com/repos/b3belov/marstek-status/releases/latest")!
    private static let lastNotifiedVersionKey = "MarstekStatus.lastNotifiedVersion"

    let installedVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private(set) var availableRelease: Release?
    @ObservationIgnored private var monitorTask: Task<Void, Never>?

    static func pageURL(for tag: String) -> URL {
        repositoryURL.appending(path: "releases/tag").appending(component: tag)
    }

    func start() {
        guard monitorTask == nil, let installedVersion, Bundle.main.bundleURL.pathExtension == "app" else { return }
        UNUserNotificationCenter.current().delegate = self
        monitorTask = Task { [weak self] in
            while !Task.isCancelled, self != nil {
                await self?.checkForUpdate(installedVersion: installedVersion)
                do { try await Task.sleep(for: .seconds(86_400)) }
                catch { return }
            }
        }
    }

    func stop() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    private func checkForUpdate(installedVersion: String) async {
        do {
            var request = URLRequest(url: Self.latestReleaseURL, timeoutInterval: 15)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, !Task.isCancelled else { return }
            let release = try JSONDecoder().decode(Release.self, from: data)
            guard release.version.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+(?:\.[0-9A-Za-z.]+)?/) != nil else { return }
            guard release.isNewer(than: installedVersion) else {
                availableRelease = nil
                return
            }
            availableRelease = release
            try await notifyAbout(release)
        } catch {
            // A failed check can be retried on the next scheduled check or app launch.
        }
    }

    private func notifyAbout(_ release: Release) async throws {
        let defaults = UserDefaults.standard
        if let lastNotified = defaults.string(forKey: Self.lastNotifiedVersionKey),
           !release.isNewer(than: lastNotified) { return }

        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert]), !Task.isCancelled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Marstek Status \(release.version) is available"
        content.body = "View the release on GitHub."
        content.userInfo = ["releaseTag": release.tag]
        let request = UNNotificationRequest(identifier: "marstek-release-\(release.version)", content: content, trigger: nil)
        try await center.add(request)
        defaults.set(release.version, forKey: Self.lastNotifiedVersionKey)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let tag = response.notification.request.content.userInfo["releaseTag"] as? String else { return }
        await MainActor.run { _ = NSWorkspace.shared.open(Self.pageURL(for: tag)) }
    }
}
