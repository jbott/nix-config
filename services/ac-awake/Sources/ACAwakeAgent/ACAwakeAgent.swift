import AppKit
import Darwin
import Dispatch
import OSLog
import UserNotifications
import WidgetKit
import notify

@main
@MainActor
final class ACAwakeAgent: NSObject, UNUserNotificationCenterDelegate {
    private static let notificationID = "org.nixos.ac-awake.status"
    private let logger = Logger(subsystem: IPC.subsystem, category: "agent")
    private let notifications: UNUserNotificationCenter?
    private var previousState: DaemonState?
    private var dismissal: DispatchWorkItem?

    private init(notificationsEnabled: Bool) {
        notifications = notificationsEnabled ? UNUserNotificationCenter.current() : nil
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let agent = ACAwakeAgent(notificationsEnabled: !CommandLine.arguments.contains("--no-notifications"))

        let signals = [SIGTERM, SIGINT].map { signalNumber in
            signal(signalNumber, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
            source.setEventHandler { exit(EXIT_SUCCESS) }
            source.resume()
            return source
        }

        agent.registerControlExtension()
        var token: Int32 = 0
        let status = notify_register_dispatch(IPC.stateNotification, &token, .main) { [weak agent] _ in
            MainActor.assumeIsolated { agent?.stateDidChange() }
        }
        guard status == NOTIFY_STATUS_OK else {
            agent.logger.error("Could not watch daemon state (notify status \(status, privacy: .public))")
            exit(EXIT_FAILURE)
        }

        agent.previousState = IPC.readState()
        ControlCenter.shared.reloadAllControls()
        agent.requestNotificationAuthorization()

        withExtendedLifetime((agent, signals)) { app.run() }
        notify_cancel(token)
    }

    private func registerControlExtension() {
        runRegistrationTool(
            "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister",
            arguments: ["-f", Bundle.main.bundleURL.path(percentEncoded: false)],
            name: "lsregister"
        )
        guard let url = Bundle.main.builtInPlugInsURL?.appending(path: "ACAwakeControl.appex") else {
            logger.error("Could not locate bundled Control Center extension")
            return
        }
        runRegistrationTool("/usr/bin/pluginkit", arguments: ["-a", url.path(percentEncoded: false)], name: "pluginkit")
    }

    private func runRegistrationTool(_ path: String, arguments: [String], name: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            logger.error("Could not run \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return
        }
        process.waitUntilExit()
        if process.terminationStatus == 0 {
            logger.notice("\(name, privacy: .public) succeeded")
        } else {
            logger.error("\(name, privacy: .public) exited with status \(process.terminationStatus, privacy: .public)")
        }
    }

    private func requestNotificationAuthorization() {
        guard let notifications else { return }
        notifications.delegate = self
        notifications.requestAuthorization(options: [.alert]) { [logger] granted, error in
            if let error {
                logger.error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
            } else {
                logger.notice("Notification authorization \(granted ? "granted" : "denied", privacy: .public)")
            }
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        .banner
    }

    private func stateDidChange() {
        let old = previousState
        let state = IPC.readState()
        previousState = state

        let awake = state?.effectiveAwake == true
        let display = state?.displayAwake == true
        if old?.effectiveAwake != state?.effectiveAwake || old?.displayAwake != state?.displayAwake
            || old?.mode != state?.mode || old?.lowBattery != state?.lowBattery
            || old?.daemonRunning != state?.daemonRunning || old?.remainingMinutes != state?.remainingMinutes
        {
            ControlCenter.shared.reloadAllControls()
            let mode = state.map { String(describing: $0.mode) } ?? "unavailable"
            let reason = state.map { String(describing: $0.reason) } ?? "unavailable"
            logger.notice(
                "Daemon state changed: mode=\(mode, privacy: .public), awake=\(awake, privacy: .public), display=\(display, privacy: .public), reason=\(reason, privacy: .public)"
            )
        }

        guard let notifications, let old, state?.reason != .startup else { return }
        let body: String
        if let state, awake, !old.effectiveAwake {
            body = awakeMessage(state)
        } else if old.effectiveAwake && !awake {
            body = sleepMessage(state)
        } else if old.displayAwake != display {
            body = display ? "Display staying awake" : "Display sleep restored"
        } else {
            return
        }
        postNotification(body, using: notifications)
    }

    private func awakeMessage(_ state: DaemonState) -> String {
        if state.remainingMinutes > 0 {
            let duration = Duration.seconds(Int64(state.remainingMinutes) * 60)
            return "Keeping Mac awake (\(duration.formatted(.units(allowed: [.hours, .minutes], width: .narrow))))"
        }
        return state.mode == .auto ? "Keeping Mac awake (AC power)" : "Keeping Mac awake (manual)"
    }

    private func sleepMessage(_ state: DaemonState?) -> String {
        guard let state, state.daemonRunning else { return "Sleep restored (daemon stopped)" }
        switch state.reason {
        case .battery: return "Sleep restored (on battery)"
        case .lowBattery: return "Sleep restored (low battery)"
        case .timerExpired: return "Sleep restored (timer ended)"
        default: return "Sleep restored (manual)"
        }
    }

    private func postNotification(_ body: String, using notifications: UNUserNotificationCenter) {
        let content = UNMutableNotificationContent()
        content.title = "AC Awake"
        content.body = body
        let id = Self.notificationID
        notifications.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { [logger] error in
            if let error {
                logger.error("Could not post notification: \(error.localizedDescription, privacy: .public)")
            }
        }

        dismissal?.cancel()
        let dismissal = DispatchWorkItem {
            notifications.removeDeliveredNotifications(withIdentifiers: [id])
        }
        self.dismissal = dismissal
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: dismissal)
    }
}
