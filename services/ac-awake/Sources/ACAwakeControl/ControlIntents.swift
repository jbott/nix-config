import AppIntents
import OSLog
import WidgetKit

private let logger = Logger(subsystem: IPC.subsystem, category: "control")

struct SetAwakeControlIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Set Keep Awake"
    static let openAppWhenRun = false
    static let isDiscoverable = true

    @Parameter(title: "Keep Awake")
    var value: Bool

    func perform() async throws -> some IntentResult {
        logger.notice("Set Keep Awake to \(value, privacy: .public)")
        logResult(IPC.send(value ? .controlOn : .controlOff, waitTimeoutMs: 1500))
        ControlCenter.shared.reloadAllControls()
        return .result()
    }
}

struct SetDisplayAwakeControlIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Set Display Awake"
    static let openAppWhenRun = false
    static let isDiscoverable = true

    @Parameter(title: "Display Awake")
    var value: Bool

    func perform() async throws -> some IntentResult {
        logger.notice("Set Display Awake to \(value, privacy: .public)")
        logResult(IPC.send(value ? .displayOn : .displayOff, waitTimeoutMs: 1500))
        ControlCenter.shared.reloadAllControls()
        return .result()
    }
}

private func logResult(_ state: DaemonState?) {
    guard let state else {
        logger.error("Daemon did not acknowledge the control command")
        return
    }
    let mode = String(describing: state.mode)
    logger.notice(
        "Daemon state: mode=\(mode, privacy: .public), awake=\(state.effectiveAwake, privacy: .public), display=\(state.displayAwake, privacy: .public), running=\(state.daemonRunning, privacy: .public)"
    )
}
