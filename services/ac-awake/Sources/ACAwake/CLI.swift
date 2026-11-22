import ACAwakeIPC

let usage = """
    Usage:
      ac-awake daemon [--dry-run] [--poll-secs N] [--battery-floor N] [--no-display-sleep]
      ac-awake status
      ac-awake auto
      ac-awake on [15m|30m|1h|2h|4h|8h] [--display]
      ac-awake off
      ac-awake toggle
      ac-awake display [on|off|toggle]
      ac-awake --help | -h

      --dry-run           Log changes without applying them
      --poll-secs N       Reconcile every N seconds (default: 5, minimum: 1)
      --battery-floor N   Allow sleep at or below N% on battery (0–95, default: 15; 0 disables)
      --no-display-sleep  Skip display sleep when the lid closes
    """

struct AwakeError: Error, CustomStringConvertible {
    let description: String

    init(_ description: String) {
        self.description = description
    }
}

struct Options: Equatable {
    var dryRun = false
    var pollSecs: UInt64 = 5
    var noDisplaySleep = false
    var batteryFloorPercent = 15
}

enum Command: Equatable {
    case daemon(Options)
    case status
    case control([ControlCommand])
    case help
}

func parseCommand(_ arguments: [String]) throws -> Command {
    var args = arguments.makeIterator()
    switch args.next() {
    case "daemon":
        var options = Options()
        while let arg = args.next() {
            switch arg {
            case "--dry-run":
                options.dryRun = true
            case "--no-display-sleep":
                options.noDisplaySleep = true
            case "--poll-secs":
                guard let value = args.next(), let seconds = UInt64(value), seconds >= 1 else {
                    throw AwakeError("--poll-secs requires an integer of at least 1")
                }
                options.pollSecs = seconds
            case "--battery-floor":
                guard let value = args.next(), let percent = Int(value), (0...95).contains(percent) else {
                    throw AwakeError("--battery-floor requires an integer from 0 to 95")
                }
                options.batteryFloorPercent = percent
            case "--help", "-h":
                if args.next() == nil { return .help }
                fallthrough
            default:
                throw AwakeError("unknown daemon argument \(arg.debugDescription)")
            }
        }
        return .daemon(options)
    case "status":
        switch args.next() {
        case nil:
            return .status
        case let arg?:
            if (arg == "--help" || arg == "-h") && args.next() == nil { return .help }
            throw AwakeError("unknown status argument \(arg.debugDescription)")
        }
    case "auto" where arguments.count == 1:
        return .control([.setAuto])
    case "off" where arguments.count == 1:
        return .control([.setOff])
    case "toggle" where arguments.count == 1:
        return .control([.toggle])
    case "on":
        let durations: [String: ControlCommand] = [
            "15m": .on15m, "30m": .on30m, "1h": .on1h, "2h": .on2h, "4h": .on4h, "8h": .on8h,
        ]
        var timed: ControlCommand?
        var display = false
        while let arg = args.next() {
            if arg == "--display", !display {
                display = true
            } else if timed == nil, let duration = durations[arg] {
                timed = duration
            } else {
                throw AwakeError("unexpected on argument \(arg.debugDescription)")
            }
        }
        return .control([timed ?? .setOn] + (display ? [.displayOn] : []))
    case "display":
        let arg = args.next() ?? "toggle"
        guard args.next() == nil else {
            throw AwakeError("display takes at most one argument")
        }
        switch arg {
        case "on": return .control([.displayOn])
        case "off": return .control([.displayOff])
        case "toggle": return .control([.displayToggle])
        default: throw AwakeError("unknown display argument \(arg.debugDescription)")
        }
    case let arg?:
        if (arg == "--help" || arg == "-h") && args.next() == nil { return .help }
        throw AwakeError("unknown command \(arg.debugDescription)")
    case nil:
        throw AwakeError("expected a command")
    }
}

func daemonStatus(_ state: DaemonState?) -> String {
    func show(_ value: Bool?) -> String { value.map { $0 ? "on" : "off" } ?? "unknown" }
    var lines = [
        "Daemon: \(state?.daemonRunning == true ? "running" : "stopped")",
        "Mode: \(state.map { String(describing: $0.mode) } ?? "unknown")",
        "Awake: \(show(state?.effectiveAwake))",
        "Display awake: \(show(state?.displayAwake))",
    ]
    if let state, state.remainingMinutes > 0 {
        lines.append("Timer: \(state.remainingMinutes)m remaining")
    }
    if state?.lowBattery == true {
        lines.append("Low-battery cutoff: active")
    }
    return lines.joined(separator: "\n")
}
