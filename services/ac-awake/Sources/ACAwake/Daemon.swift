import ACAwakeIPC
import CoreFoundation
import Darwin
import Dispatch
import Foundation
import IOKit.ps
import IOKit.pwr_mgt
import OSLog
import notify

@MainActor
final class Daemon {
    private enum Assertion {
        case live(IOPMAssertionID)
        case dryRun
    }

    private let options: Options
    private let clock = SuspendingClock()
    private let logger = Logger(subsystem: IPC.subsystem, category: "daemon")
    private var policy: Policy
    private var assertions: [Power.AssertionType: Assertion] = [:]
    private var deadlineTimer: (at: SuspendingClock.Instant, timer: CFRunLoopTimer)?
    private var stateToken: Int32 = 0
    private var state = DaemonState()
    private var shutdownRequested = false

    init(options: Options) {
        self.options = options
        policy = Policy(noDisplaySleep: options.noDisplaySleep, batteryFloorPercent: options.batteryFloorPercent)
    }

    func run() throws {
        guard options.dryRun || geteuid() == 0 else {
            throw AwakeError("daemon requires root (use --dry-run to preview changes)")
        }

        let signals = [SIGINT, SIGTERM].map(watchSignal)
        defer { signals.forEach { $0.cancel() } }

        let registration = notify_register_check(IPC.stateNotification, &stateToken)
        guard registration == NOTIFY_STATUS_OK else {
            throw AwakeError("register state notification: notify error \(registration)")
        }
        defer { notify_cancel(stateToken) }
        state.generation = IPC.readState()?.generation ?? 0

        var commandTokens: [Int32] = []
        defer { commandTokens.forEach { notify_cancel($0) } }
        for command in ControlCommand.allCases {
            var token: Int32 = 0
            let result = notify_register_dispatch(command.rawValue, &token, .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.receive(command) }
            }
            guard result == NOTIFY_STATUS_OK else {
                throw AwakeError("register \(command.rawValue): notify error \(result)")
            }
            commandTokens.append(token)
        }

        guard let source = IOPSNotificationCreateRunLoopSource(
            { _ in CFRunLoopStop(CFRunLoopGetMain()) }, nil
        )?.takeRetainedValue() else {
            throw AwakeError("watch power sources")
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        defer { CFRunLoopSourceInvalidate(source) }

        let interval = Double(options.pollSecs)
        let pollTimer = try timer(after: interval, repeating: interval)
        defer {
            CFRunLoopTimerInvalidate(pollTimer)
            if let deadlineTimer { CFRunLoopTimerInvalidate(deadlineTimer.timer) }
        }

        log("started (dry-run=\(options.dryRun), poll interval=\(options.pollSecs)s,"
            + " battery floor=\(options.batteryFloorPercent)%, display sleep=\(!options.noDisplaySleep))")
        defer {
            var stopping = state
            stopping.daemonRunning = false
            stopping.effectiveAwake = false
            stopping.displayAwake = false
            stopping.remainingMinutes = 0
            stopping.reason = .shutdown
            logChanges(to: stopping)
            publish(stopping)
            policy.shutdown(
                systemAssertionHeld: assertions[.system] != nil,
                displayAssertionHeld: assertions[.display] != nil
            ).forEach(apply)
            log("stopped")
        }
        let initial = try Power.snapshot()
        if initial.sleepDisabled == true {
            // Older versions kept the Mac awake with `pmset disablesleep`, which outlives the
            // daemon and blocks every kind of sleep.
            log("clearing SleepDisabled, which ac-awake no longer uses")
            do {
                try pmset(["-a", "disablesleep", "0"])
            } catch {
                log("\(error)", isError: true)
            }
        }
        try reconcile(initial)
        while !shutdownRequested {
            CFRunLoopRun()
            if !shutdownRequested, let snapshot = readSnapshot() {
                try reconcile(snapshot)
            }
        }
    }

    private func watchSignal(_ number: Int32) -> any DispatchSourceSignal {
        let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        signal(number, SIG_IGN)
        source.setEventHandler { [weak self] in
            self?.log("received shutdown signal \(number)")
            self?.shutdownRequested = true
            CFRunLoopStop(CFRunLoopGetMain())
        }
        source.resume()
        return source
    }

    private func readSnapshot() -> Snapshot? {
        do {
            return try Power.snapshot()
        } catch {
            log("read power state: \(error)", isError: true)
            return policy.snapshot
        }
    }

    private func receive(_ command: ControlCommand) {
        guard !shutdownRequested else { return }
        let name = command.rawValue.dropFirst("\(IPC.subsystem).cmd.".count)
        log("command received: \(name)")
        guard let snapshot = readSnapshot() else { return }
        do {
            try reconcile(snapshot, command: command)
        } catch {
            log("\(error)", isError: true)
        }
    }

    private func reconcile(_ snapshot: Snapshot, command: ControlCommand? = nil) throws {
        let now = clock.now
        let previousManualUntil = policy.manualUntil
        if let command {
            policy.applyCommand(command, at: now, currentOnAC: snapshot.onAC)
        }
        let actions = policy.reconcile(
            now, snapshot,
            systemAssertionHeld: assertions[.system] != nil,
            displayAssertionHeld: assertions[.display] != nil
        )
        let next = DaemonState(
            mode: policy.mode,
            effectiveAwake: policy.effectiveAwake,
            displayAwake: policy.effectiveDisplayAwake,
            onAC: snapshot.onAC,
            lowBattery: policy.lowBattery,
            daemonRunning: true,
            reason: policy.lastReason,
            remainingMinutes: policy.remainingMinutes(at: now),
            generation: state.generation
        )
        logChanges(to: next)
        if previousManualUntil != policy.manualUntil {
            if policy.manualUntil != nil {
                log("timer set: \(next.remainingMinutes)m")
            } else {
                log(next.reason == .timerExpired ? "timer expired" : "timer cleared")
            }
        }
        actions.forEach(apply)
        if policy.lidSleepDisabled == true, !actions.contains(.setLidSleepDisabled(true)), !options.dryRun {
            // powerd clears the shared bit when its own reason for setting it ends. Setting it
            // again is idempotent, and the kernel offers no way to read it back.
            do {
                try Power.setLidSleepDisabled(true)
            } catch {
                log("\(error)", isError: true)
            }
        }
        if command != nil || next != state { publish(next) }

        let nextMinute = policy.manualUntil?.advanced(
            by: .seconds(-60 * (Int(next.remainingMinutes) - 1))
        )
        let deadline = [nextMinute, policy.batteryCheckAt].compactMap { $0 }.min()
        if deadline == deadlineTimer?.at, deadlineTimer.map({ CFRunLoopTimerIsValid($0.timer) }) != false {
            return
        }
        if let deadlineTimer { CFRunLoopTimerInvalidate(deadlineTimer.timer) }
        deadlineTimer = nil
        if let deadline {
            let duration = clock.now.duration(to: deadline).components
            let seconds = Double(duration.seconds) + Double(duration.attoseconds) / 1e18
            deadlineTimer = (deadline, try timer(after: max(0, seconds)))
        }
    }

    private func publish(_ next: DaemonState) {
        var next = next
        next.generation &+= 1
        let written = notify_set_state(stateToken, next.encode())
        guard written == NOTIFY_STATUS_OK else {
            log("set state: notify error \(written)", isError: true)
            return
        }
        state = next
        let posted = notify_post(IPC.stateNotification)
        if posted != NOTIFY_STATUS_OK {
            log("post state notification: notify error \(posted)", isError: true)
        }
    }

    private func logChanges(to next: DaemonState) {
        if state.daemonRunning, state.onAC != next.onAC {
            log(next.onAC ? "power source: Battery -> AC" : "power source: AC -> Battery")
        }
        if state.mode != next.mode {
            log("mode \(state.mode) -> \(next.mode)")
        }
        if state.effectiveAwake != next.effectiveAwake {
            log("awake \(next.effectiveAwake ? "ON" : "OFF") (mode=\(next.mode), reason=\(next.reason))")
        }
        if state.displayAwake != next.displayAwake {
            log("display awake \(next.displayAwake ? "ON" : "OFF")")
        }
        if state.lowBattery != next.lowBattery {
            let level = policy.snapshot?.batteryPercent.map { " (\($0)%)" } ?? ""
            log((next.lowBattery ? "low-battery cutoff" : "low-battery cutoff cleared") + level)
        }
    }

    private func timer(after delay: Double, repeating interval: Double = 0) throws -> CFRunLoopTimer {
        guard let timer = CFRunLoopTimerCreateWithHandler(
            nil, CFAbsoluteTimeGetCurrent() + delay, interval, 0, 0,
            { _ in CFRunLoopStop(CFRunLoopGetMain()) }
        ) else {
            throw AwakeError("create run-loop timer")
        }
        CFRunLoopAddTimer(CFRunLoopGetMain(), timer, .defaultMode)
        return timer
    }

    private func apply(_ action: Action) {
        do {
            switch action {
            case .acquireSystemAssertion:
                try acquire(.system)
            case .releaseSystemAssertion:
                try release(.system)
            case .acquireDisplayAssertion:
                try acquire(.display)
            case .releaseDisplayAssertion:
                try release(.display)
            case .setLidSleepDisabled(let disabled):
                let change = disabled ? "disable lid sleep" : "restore lid sleep"
                if options.dryRun {
                    log("dry-run: would \(change)")
                } else {
                    try Power.setLidSleepDisabled(disabled)
                    log(disabled ? "lid sleep disabled" : "lid sleep restored")
                }
            case .displaySleepNow:
                try pmset(["displaysleepnow"])
            case .sleepNow:
                try pmset(["sleepnow"])
            }
        } catch {
            log("\(error)", isError: true)
        }
    }

    private func acquire(_ type: Power.AssertionType) throws {
        if options.dryRun {
            assertions[type] = .dryRun
            log("dry-run: would hold \(type.rawValue) assertion")
        } else {
            assertions[type] = .live(try Power.acquireAssertion(type))
            log("holding \(type.rawValue) assertion")
        }
    }

    private func release(_ type: Power.AssertionType) throws {
        switch assertions[type] {
        case .live(let id):
            try Power.releaseAssertion(id, type: type)
            log("released \(type.rawValue) assertion")
        case .dryRun:
            log("dry-run: would release \(type.rawValue) assertion")
        case nil:
            return
        }
        assertions[type] = nil
    }

    private func pmset(_ arguments: [String]) throws {
        let command = "/usr/bin/pmset " + arguments.joined(separator: " ")
        if options.dryRun {
            log("dry-run: would run \(command)")
            return
        }
        log("running \(command)")
        let process = Process()
        let outputPipe = Pipe()
        let finished = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outputPipe
        process.standardError = outputPipe
        process.terminationHandler = { @Sendable _ in finished.signal() }
        do {
            try process.run()
        } catch {
            throw AwakeError("\(command): \(error.localizedDescription)")
        }

        let output = outputPipe.fileHandleForReading.readDataToEndOfFile()
        finished.wait()
        guard process.terminationReason == .exit && process.terminationStatus == 0 else {
            let status = process.terminationReason == .exit ? "exit status" : "signal"
            let message = String(decoding: output, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw AwakeError("\(command) failed (\(status): \(process.terminationStatus)): \(message)")
        }
    }

    private func log(_ message: String, isError: Bool = false) {
        if isError {
            logger.error("\(message, privacy: .public)")
        } else {
            logger.notice("\(message, privacy: .public)")
        }
        writeError("\(Date().formatted(.iso8601)) \(message)")
    }
}
