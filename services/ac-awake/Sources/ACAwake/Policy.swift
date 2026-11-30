import ACAwakeIPC

struct Snapshot {
    var onAC: Bool
    var lidClosed: Bool?
    var externalDisplay: Bool?
    var batteryPercent: Int? = nil
    /// The persistent `pmset disablesleep` flag. ac-awake no longer sets it; the daemon only
    /// clears a stale value at startup.
    var sleepDisabled: Bool? = nil
    /// Shown by `ac-awake status` only. ac-awake's own lid override also makes this false.
    var lidCausesSleep: Bool? = nil

    /// An external display on AC keeps a closed lid awake without ac-awake.
    var desktopMode: Bool { onAC && externalDisplay != false }
}

enum Action: Equatable {
    case acquireSystemAssertion
    case releaseSystemAssertion
    case acquireDisplayAssertion
    case releaseDisplayAssertion
    case setLidSleepDisabled(Bool)
    case displaySleepNow
    case sleepNow
}

struct Policy {
    private let noDisplaySleep: Bool
    private let batteryFloorPercent: Int
    private(set) var snapshot: Snapshot?
    private(set) var mode: AwakeMode = .auto
    private(set) var displayRequested = false
    private(set) var manualUntil: SuspendingClock.Instant?
    private(set) var lowBattery = false
    private(set) var lastReason: StateReason = .startup
    private(set) var effectiveAwake = false
    private(set) var effectiveDisplayAwake = false
    private(set) var batteryCheckAt: SuspendingClock.Instant?
    /// The lid override last requested; nil until the first reconcile, so startup always
    /// applies it and clears one left behind by a crashed daemon.
    private(set) var lidSleepDisabled: Bool?

    init(noDisplaySleep: Bool = false, batteryFloorPercent: Int = 15) {
        self.noDisplaySleep = noDisplaySleep
        self.batteryFloorPercent = batteryFloorPercent
    }

    mutating func applyCommand(_ command: ControlCommand, at now: SuspendingClock.Instant, currentOnAC: Bool) {
        lastReason = .manual
        switch command {
        case .setAuto:
            setMode(.auto)
        case .setOn:
            setMode(.on)
        case .setOff:
            setMode(.off)
        case .controlOn:
            setMode(currentOnAC ? .auto : .on)
        case .controlOff:
            setMode(currentOnAC ? .off : .auto)
            displayRequested = false
        case .toggle:
            applyCommand(effectiveAwake ? .controlOff : .controlOn, at: now, currentOnAC: currentOnAC)
        case .displayOn:
            if mode != .on && !effectiveAwake {
                applyCommand(.controlOn, at: now, currentOnAC: currentOnAC)
            }
            displayRequested = true
        case .displayOff:
            displayRequested = false
        case .displayToggle:
            applyCommand(displayRequested ? .displayOff : .displayOn, at: now, currentOnAC: currentOnAC)
        case .on15m:
            setMode(.on, until: now.advanced(by: .seconds(15 * 60)))
        case .on30m:
            setMode(.on, until: now.advanced(by: .seconds(30 * 60)))
        case .on1h:
            setMode(.on, until: now.advanced(by: .seconds(60 * 60)))
        case .on2h:
            setMode(.on, until: now.advanced(by: .seconds(120 * 60)))
        case .on4h:
            setMode(.on, until: now.advanced(by: .seconds(240 * 60)))
        case .on8h:
            setMode(.on, until: now.advanced(by: .seconds(480 * 60)))
        }
    }

    private mutating func setMode(_ mode: AwakeMode, until: SuspendingClock.Instant? = nil) {
        self.mode = mode
        manualUntil = until
        if mode == .off { displayRequested = false }
    }

    mutating func reconcile(
        _ now: SuspendingClock.Instant,
        _ snapshot: Snapshot,
        systemAssertionHeld: Bool,
        displayAssertionHeld: Bool
    ) -> [Action] {
        let previous = self.snapshot
        self.snapshot = snapshot
        if let previous, previous.onAC != snapshot.onAC {
            lastReason = snapshot.onAC ? .acPower : .battery
        }

        if mode == .on, let manualUntil, now >= manualUntil {
            setMode(.auto)
            displayRequested = false
            lastReason = .timerExpired
        }

        updateBatteryCutoff(snapshot)
        let wasAwake = effectiveAwake
        switch mode {
        case .auto: effectiveAwake = snapshot.onAC
        case .on: effectiveAwake = !lowBattery
        case .off: effectiveAwake = false
        }
        if !effectiveAwake { displayRequested = false }

        let lidWouldCauseSleep = snapshot.lidClosed == true && !snapshot.desktopMode
        effectiveDisplayAwake = displayRequested && effectiveAwake && !lidWouldCauseSleep

        var actions: [Action] = []
        if effectiveAwake != systemAssertionHeld {
            actions.append(effectiveAwake ? .acquireSystemAssertion : .releaseSystemAssertion)
        }
        if effectiveDisplayAwake != displayAssertionHeld {
            actions.append(effectiveDisplayAwake ? .acquireDisplayAssertion : .releaseDisplayAssertion)
        }
        // powerd sets the same kernel bit in desktop mode; leave it set there rather than
        // clearing powerd's override.
        let disableLidSleep = effectiveAwake || snapshot.desktopMode
        if lidSleepDisabled != disableLidSleep {
            lidSleepDisabled = disableLidSleep
            actions.append(.setLidSleepDisabled(disableLidSleep))
        }

        if effectiveAwake {
            batteryCheckAt = nil
            if !noDisplaySleep, previous?.lidClosed == false, lidWouldCauseSleep {
                actions.append(.displaySleepNow)
            }
        } else if wasAwake {
            batteryCheckAt = now.advanced(by: .seconds(2))
        } else if let deadline = batteryCheckAt, now >= deadline {
            batteryCheckAt = nil
            if lidWouldCauseSleep { actions.append(.sleepNow) }
        }
        return actions
    }

    func remainingMinutes(at now: SuspendingClock.Instant) -> UInt16 {
        guard let manualUntil, now < manualUntil else { return 0 }
        let remaining = now.duration(to: manualUntil).components
        let roundedSeconds = remaining.seconds + (remaining.attoseconds > 0 ? 1 : 0)
        return UInt16(clamping: (roundedSeconds + 59) / 60)
    }

    private mutating func updateBatteryCutoff(_ snapshot: Snapshot) {
        let wasLow = lowBattery
        if snapshot.onAC || mode != .on || batteryFloorPercent == 0 {
            lowBattery = false
        } else if let percent = snapshot.batteryPercent {
            if percent <= batteryFloorPercent {
                lowBattery = true
            } else if percent >= min(100, batteryFloorPercent + 5) {
                lowBattery = false
            }
        }
        if lowBattery {
            lastReason = .lowBattery
        } else if wasLow && lastReason == .lowBattery {
            lastReason = .battery
        }
    }

    func shutdown(systemAssertionHeld: Bool, displayAssertionHeld: Bool) -> [Action] {
        var actions: [Action] = []
        if displayAssertionHeld { actions.append(.releaseDisplayAssertion) }
        if systemAssertionHeld { actions.append(.releaseSystemAssertion) }
        actions.append(.setLidSleepDisabled(snapshot?.desktopMode ?? false))
        return actions
    }
}
