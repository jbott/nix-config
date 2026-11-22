import ACAwakeIPC
import Testing
@testable import ACAwake

@Test func parsesDaemonOptions() throws {
    #expect(try parseCommand(["daemon"]) == .daemon(Options()))
    #expect(
        try parseCommand(["daemon", "--no-display-sleep", "--poll-secs", "1", "--dry-run"])
            == .daemon(Options(dryRun: true, pollSecs: 1, noDisplaySleep: true))
    )
    #expect(
        try parseCommand(["daemon", "--poll-secs", "18446744073709551615"])
            == .daemon(Options(pollSecs: UInt64.max))
    )
    for floor in [0, 15, 95] {
        #expect(
            try parseCommand(["daemon", "--battery-floor", "\(floor)"])
                == .daemon(Options(batteryFloorPercent: floor))
        )
    }
}

@Test func parsesStatusAndHelp() throws {
    #expect(try parseCommand(["status"]) == .status)
    for args in [["--help"], ["-h"], ["daemon", "-h"], ["status", "--help"]] {
        #expect(try parseCommand(args) == .help)
    }
}

@Test(arguments: [
    [],
    ["unknown"],
    ["daemon", "--unknown"],
    ["status", "--dry-run"],
    ["--help", "--unknown"],
    ["daemon", "-h", "--unknown"],
    ["auto", "--display"],
    ["off", "15m"],
    ["toggle", "on"],
    ["on", "3h"],
    ["on", "30m", "2h"],
    ["on", "--display", "--display"],
    ["display", "--on"],
    ["display", "off", "toggle"],
])
func rejectsUnknownCommandsAndArguments(_ args: [String]) {
    #expect(throws: AwakeError.self) { try parseCommand(args) }
}

@Test(arguments: [nil, "0", "-1", "1.5", "18446744073709551616"] as [String?])
func rejectsMissingAndInvalidPollIntervals(_ value: String?) {
    let args = ["daemon", "--poll-secs"] + (value.map { [$0] } ?? [])
    #expect(throws: AwakeError.self) { try parseCommand(args) }
}

@Test(arguments: [nil, "-1", "96", "1.5", "99999999999999999999999"] as [String?])
func rejectsMissingAndInvalidBatteryFloors(_ value: String?) {
    let args = ["daemon", "--battery-floor"] + (value.map { [$0] } ?? [])
    #expect(throws: AwakeError.self) { try parseCommand(args) }
}

@Test func parsesControlCommands() throws {
    let mappings: [([String], [ControlCommand])] = [
        (["auto"], [.setAuto]),
        (["off"], [.setOff]),
        (["on"], [.setOn]),
        (["on", "--display"], [.setOn, .displayOn]),
        (["on", "15m"], [.on15m]),
        (["on", "30m", "--display"], [.on30m, .displayOn]),
        (["on", "1h"], [.on1h]),
        (["on", "--display", "2h"], [.on2h, .displayOn]),
        (["on", "4h"], [.on4h]),
        (["on", "8h"], [.on8h]),
        (["toggle"], [.toggle]),
        (["display"], [.displayToggle]),
        (["display", "toggle"], [.displayToggle]),
        (["display", "on"], [.displayOn]),
        (["display", "off"], [.displayOff]),
    ]
    for (args, commands) in mappings {
        #expect(try parseCommand(args) == .control(commands))
    }
}

@Test func displaysRunningAndStoppedDaemonStates() {
    #expect(daemonStatus(nil) == """
        Daemon: stopped
        Mode: unknown
        Awake: unknown
        Display awake: unknown
        """)
    #expect(daemonStatus(DaemonState(mode: .on, effectiveAwake: true, displayAwake: true, daemonRunning: true)) == """
        Daemon: running
        Mode: on
        Awake: on
        Display awake: on
        """)
    #expect(daemonStatus(DaemonState(mode: .on, lowBattery: true, daemonRunning: true, remainingMinutes: 42)) == """
        Daemon: running
        Mode: on
        Awake: off
        Display awake: off
        Timer: 42m remaining
        Low-battery cutoff: active
        """)
}
