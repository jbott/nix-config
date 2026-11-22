import ACAwakeIPC
import Testing

@Test func packedStateUsesTheWireLayout() {
    let state = DaemonState(
        mode: .off,
        effectiveAwake: true,
        displayAwake: true,
        onAC: true,
        lowBattery: true,
        daemonRunning: true,
        reason: .shutdown,
        remainingMinutes: 0x2468,
        generation: 0x89ab_cdef
    )
    let raw: UInt64 = 0x89ab_cdef_2468_067e
    #expect(state.encode() == raw)
    #expect(DaemonState.decode(raw) == state)
    #expect(DaemonState().encode() == 0)
    #expect(DaemonState.decode(0) == DaemonState())
}

@Test func wireFlagsDecodeIndependently() {
    #expect(DaemonState.decode(1 << 2) == DaemonState(effectiveAwake: true))
    #expect(DaemonState.decode(1 << 3) == DaemonState(displayAwake: true))
    #expect(DaemonState.decode(1 << 4) == DaemonState(onAC: true))
    #expect(DaemonState.decode(1 << 5) == DaemonState(lowBattery: true))
    #expect(DaemonState.decode(1 << 6) == DaemonState(daemonRunning: true))
}

@Test func unknownModesAndReasonsFallBackAndReservedBitsAreIgnored() {
    let decoded = DaemonState.decode(UInt64.max)
    #expect(decoded.mode == .auto)
    #expect(decoded.reason == .startup)
    #expect(decoded.remainingMinutes == UInt16.max)
    #expect(decoded.generation == UInt32.max)
    #expect(decoded.encode() == 0xffff_ffff_ffff_007c)
}

@Test func commandNotificationNamesMatchTheWireContract() {
    let names = [
        "set-auto", "set-on", "set-off", "toggle", "control-on", "control-off",
        "display-on", "display-off", "display-toggle", "on-15m", "on-30m",
        "on-1h", "on-2h", "on-4h", "on-8h",
    ]
    #expect(IPC.stateNotification == "org.nixos.ac-awake.state")
    #expect(ControlCommand.allCases.map(\.rawValue) == names.map { "org.nixos.ac-awake.cmd.\($0)" })
}
