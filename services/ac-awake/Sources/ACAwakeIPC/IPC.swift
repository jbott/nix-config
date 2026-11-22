import Darwin
import Dispatch
import Foundation
import notify

public enum AwakeMode: UInt8, Equatable, Sendable {
    case auto = 0
    case on = 1
    case off = 2
}

public enum StateReason: UInt8, Equatable, Sendable {
    case startup = 0
    case acPower = 1
    case battery = 2
    case manual = 3
    case lowBattery = 4
    case timerExpired = 5
    case shutdown = 6
}

public struct DaemonState: Equatable, Sendable {
    public var mode: AwakeMode
    public var effectiveAwake: Bool
    public var displayAwake: Bool
    public var onAC: Bool
    public var lowBattery: Bool
    public var daemonRunning: Bool
    public var reason: StateReason
    public var remainingMinutes: UInt16
    public var generation: UInt32

    public init(
        mode: AwakeMode = .auto,
        effectiveAwake: Bool = false,
        displayAwake: Bool = false,
        onAC: Bool = false,
        lowBattery: Bool = false,
        daemonRunning: Bool = false,
        reason: StateReason = .startup,
        remainingMinutes: UInt16 = 0,
        generation: UInt32 = 0
    ) {
        self.mode = mode
        self.effectiveAwake = effectiveAwake
        self.displayAwake = displayAwake
        self.onAC = onAC
        self.lowBattery = lowBattery
        self.daemonRunning = daemonRunning
        self.reason = reason
        self.remainingMinutes = remainingMinutes
        self.generation = generation
    }

    public func encode() -> UInt64 {
        var raw = UInt64(mode.rawValue)
        if effectiveAwake { raw |= 1 << 2 }
        if displayAwake { raw |= 1 << 3 }
        if onAC { raw |= 1 << 4 }
        if lowBattery { raw |= 1 << 5 }
        if daemonRunning { raw |= 1 << 6 }
        raw |= UInt64(reason.rawValue) << 8
        raw |= UInt64(remainingMinutes) << 16
        raw |= UInt64(generation) << 32
        return raw
    }

    public static func decode(_ raw: UInt64) -> DaemonState {
        DaemonState(
            mode: AwakeMode(rawValue: UInt8(raw & 0x3)) ?? .auto,
            effectiveAwake: raw & (1 << 2) != 0,
            displayAwake: raw & (1 << 3) != 0,
            onAC: raw & (1 << 4) != 0,
            lowBattery: raw & (1 << 5) != 0,
            daemonRunning: raw & (1 << 6) != 0,
            reason: StateReason(rawValue: UInt8((raw >> 8) & 0xf)) ?? .startup,
            remainingMinutes: UInt16(truncatingIfNeeded: raw >> 16),
            generation: UInt32(raw >> 32)
        )
    }
}

public enum ControlCommand: String, CaseIterable, Sendable {
    case setAuto = "org.nixos.ac-awake.cmd.set-auto"
    case setOn = "org.nixos.ac-awake.cmd.set-on"
    case setOff = "org.nixos.ac-awake.cmd.set-off"
    case toggle = "org.nixos.ac-awake.cmd.toggle"
    case controlOn = "org.nixos.ac-awake.cmd.control-on"
    case controlOff = "org.nixos.ac-awake.cmd.control-off"
    case displayOn = "org.nixos.ac-awake.cmd.display-on"
    case displayOff = "org.nixos.ac-awake.cmd.display-off"
    case displayToggle = "org.nixos.ac-awake.cmd.display-toggle"
    case on15m = "org.nixos.ac-awake.cmd.on-15m"
    case on30m = "org.nixos.ac-awake.cmd.on-30m"
    case on1h = "org.nixos.ac-awake.cmd.on-1h"
    case on2h = "org.nixos.ac-awake.cmd.on-2h"
    case on4h = "org.nixos.ac-awake.cmd.on-4h"
    case on8h = "org.nixos.ac-awake.cmd.on-8h"
}

public enum IPC {
    public static let subsystem = "org.nixos.ac-awake"
    public static let stateNotification = "org.nixos.ac-awake.state"

    public static func readState() -> DaemonState? {
        var token: Int32 = 0
        guard notify_register_check(stateNotification, &token) == NOTIFY_STATUS_OK else { return nil }
        defer { notify_cancel(token) }

        var raw: UInt64 = 0
        guard notify_get_state(token, &raw) == NOTIFY_STATUS_OK, raw != 0 else { return nil }
        return DaemonState.decode(raw)
    }

    @discardableResult
    public static func send(_ command: ControlCommand, waitTimeoutMs: Int = 500) -> DaemonState? {
        let beforeGen = readState()?.generation
        notify_post(command.rawValue)
        guard waitTimeoutMs > 0 else { return readState() }

        let deadline = DispatchTime.now() + .milliseconds(waitTimeoutMs)
        var after = readState()
        while after?.generation == beforeGen {
            let now = DispatchTime.now()
            guard now < deadline else { break }
            let wait = min(10_000_000, deadline.uptimeNanoseconds - now.uptimeNanoseconds)
            Thread.sleep(forTimeInterval: Double(wait) / 1e9)
            after = readState()
        }
        return after
    }
}
