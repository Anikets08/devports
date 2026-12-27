import AppKit
import UserNotifications

@MainActor
final class AgentNotifier: NSObject, UNUserNotificationCenterDelegate {
    /// UNUserNotificationCenter traps outside an app bundle (e.g. `swift run` or tests)
    private let center: UNUserNotificationCenter? =
        Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil

    override init() {
        super.init()
        center?.delegate = self
    }

    func requestPermission() async -> Bool {
        (try? await center?.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func notifyWaiting(_ session: AgentSession) {
        let content = UNMutableNotificationContent()
        content.title = session.name
        content.subtitle = [session.locationLabel, session.gitContext?.branch].compactMap { $0 }.joined(separator: " · ")
        if case .waiting(let reason?) = session.status {
            content.body = "Waiting on you: \(reason)"
        } else {
            content.body = "Waiting on you"
        }
        content.sound = .default
        if let pid = session.pid { content.userInfo = ["pid": Int(pid)] }
        // One notification per session: a newer one replaces the last
        center?.add(UNNotificationRequest(identifier: session.id, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard let pid = response.notification.request.content.userInfo["pid"] as? Int else { return }
        await MainActor.run { _ = AgentHost.activate(for: Int32(pid)) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@MainActor
enum AgentHost {
    /// The terminal or editor app an agent is running inside
    static func application(for pid: Int32) -> NSRunningApplication? {
        var current = pid
        for _ in 0..<12 {
            current = ProcessInspector.parentPID(for: current)
            guard current > 1 else { return nil }
            if let app = NSRunningApplication(processIdentifier: current), app.activationPolicy == .regular {
                return app
            }
        }
        return nil
    }

    static func activate(for pid: Int32) -> Bool {
        guard let url = application(for: pid)?.bundleURL else { return false }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        return true
    }
}
