import ACAwakeIPC
import Darwin
import Foundation

func writeError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

let command: Command
do {
    let args = try (0..<Int(CommandLine.argc)).dropFirst().map { index in
        guard let pointer = CommandLine.unsafeArgv[index], let arg = String(validatingCString: pointer) else {
            throw AwakeError("arguments must be UTF-8")
        }
        return arg
    }
    command = try parseCommand(args)
} catch {
    writeError("ac-awake: \(error)\n\n\(usage)")
    exit(2)
}

do {
    switch command {
    case .daemon(let options):
        try Daemon(options: options).run()
    case .status:
        let snapshot = try Power.snapshot()
        func show(_ value: Bool?) -> String { value.map(String.init) ?? "unknown" }
        print(daemonStatus(IPC.readState()))
        print("Power source: \(snapshot.onAC ? "AC" : "Battery")")
        print("Battery: \(snapshot.batteryPercent.map { "\($0)%" } ?? "unknown")")
        print("External display: \(show(snapshot.externalDisplay))")
        print("AppleClamshellState: \(show(snapshot.lidClosed))")
        print("AppleClamshellCausesSleep: \(show(snapshot.lidCausesSleep))")
        print("SleepDisabled (pmset, unused): \(show(snapshot.sleepDisabled))")
    case .control(let commands):
        guard var state = IPC.readState(), state.daemonRunning else {
            throw AwakeError("daemon is not running")
        }
        for command in commands {
            guard let updated = IPC.send(command), updated.daemonRunning else {
                throw AwakeError("daemon stopped before acknowledging the command")
            }
            guard updated.generation != state.generation else {
                throw AwakeError("daemon did not acknowledge the command")
            }
            state = updated
        }
        print(daemonStatus(state))
    case .help:
        print(usage)
    }
} catch {
    writeError("ac-awake: \(error)")
    exit(1)
}
