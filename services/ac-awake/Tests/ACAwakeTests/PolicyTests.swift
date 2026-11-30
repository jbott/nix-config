import ACAwakeIPC
import Testing
@testable import ACAwake

private let ac = Snapshot(onAC: true, lidClosed: false, externalDisplay: false)
private let battery = Snapshot(onAC: false, lidClosed: false, externalDisplay: false)
private let acClosed = Snapshot(onAC: true, lidClosed: true, externalDisplay: false)
private let batteryClosed = Snapshot(onAC: false, lidClosed: true, externalDisplay: false)

@Test func holdsAssertionAndDisablesLidSleepOnAC() {
    let now = SuspendingClock().now
    var policy = Policy()
    #expect(policy.reconcile(now, battery, systemAssertionHeld: false, displayAssertionHeld: false) == [.setLidSleepDisabled(false)])
    #expect(
        policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .setLidSleepDisabled(true)]
    )
    #expect(policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    #expect(policy.lidSleepDisabled == true)
    #expect(policy.batteryCheckAt == nil)
}

@Test func releasesAssertionAndRestoresLidSleepOnBattery() {
    let now = SuspendingClock().now
    var policy = Policy()
    #expect(
        policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .setLidSleepDisabled(true)]
    )
    #expect(
        policy.reconcile(now, battery, systemAssertionHeld: true, displayAssertionHeld: false)
            == [.releaseSystemAssertion, .setLidSleepDisabled(false)]
    )
    let deadline = now.advanced(by: .seconds(2))
    #expect(policy.batteryCheckAt == deadline)
    #expect(policy.reconcile(deadline, battery, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.batteryCheckAt == nil)
}

@Test(arguments: [true, false])
func startupAlwaysAppliesTheLidOverride(_ onAC: Bool) {
    var policy = Policy()
    let actions = policy.reconcile(SuspendingClock().now, onAC ? ac : battery, systemAssertionHeld: onAC, displayAssertionHeld: false)
    #expect(actions == [.setLidSleepDisabled(onAC)])
}

@Test func onlySleepsDisplayOncePerLidCloseOnAC() {
    let now = SuspendingClock().now
    var policy = Policy()
    #expect(policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false) == [.setLidSleepDisabled(true)])
    #expect(policy.reconcile(now, acClosed, systemAssertionHeld: true, displayAssertionHeld: false) == [.displaySleepNow])
    #expect(policy.reconcile(now, acClosed, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now, acClosed, systemAssertionHeld: true, displayAssertionHeld: false) == [.displaySleepNow])
}

@Test func skipsDisplaySleepWithAnExternalDisplayOrOptionDisabled() {
    let now = SuspendingClock().now
    for (noDisplaySleep, externalDisplay) in [(true, false), (false, true), (false, nil)] as [(Bool, Bool?)] {
        var policy = Policy(noDisplaySleep: noDisplaySleep)
        var closed = acClosed
        closed.externalDisplay = externalDisplay
        _ = policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false)
        #expect(policy.reconcile(now, closed, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    }
}

@Test func skipsDisplaySleepWhenPluggingInAnAlreadyClosedLid() {
    let now = SuspendingClock().now
    var policy = Policy()
    #expect(policy.reconcile(now, batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false) == [.setLidSleepDisabled(false)])
    #expect(
        policy.reconcile(now, acClosed, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .setLidSleepDisabled(true)]
    )
}

@Test func sleepsOnceTwoSecondsAfterUnpluggingWithLidClosed() {
    let now = SuspendingClock().now
    var policy = Policy(noDisplaySleep: true)
    _ = policy.reconcile(now, acClosed, systemAssertionHeld: true, displayAssertionHeld: false)
    #expect(
        policy.reconcile(now, batteryClosed, systemAssertionHeld: true, displayAssertionHeld: false)
            == [.releaseSystemAssertion, .setLidSleepDisabled(false)]
    )
    #expect(policy.reconcile(now.advanced(by: .milliseconds(1999)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now.advanced(by: .seconds(2)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false) == [.sleepNow])
    #expect(policy.reconcile(now.advanced(by: .seconds(3)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
}

@Test func sleepsAfterUnpluggingEvenWithAnExternalDisplay() {
    let now = SuspendingClock().now
    var policy = Policy(noDisplaySleep: true)
    var docked = acClosed
    docked.externalDisplay = true
    var undocked = batteryClosed
    undocked.externalDisplay = true
    _ = policy.reconcile(now, docked, systemAssertionHeld: true, displayAssertionHeld: false)
    #expect(
        policy.reconcile(now, undocked, systemAssertionHeld: true, displayAssertionHeld: false)
            == [.releaseSystemAssertion, .setLidSleepDisabled(false)]
    )
    #expect(policy.reconcile(now.advanced(by: .seconds(2)), undocked, systemAssertionHeld: false, displayAssertionHeld: false) == [.sleepNow])
}

@Test func usesLidStateAtTheBatteryCheck() {
    let now = SuspendingClock().now
    for snapshot in [battery, Snapshot(onAC: false, lidClosed: nil, externalDisplay: false)] {
        var policy = Policy()
        _ = policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false)
        _ = policy.reconcile(now, batteryClosed, systemAssertionHeld: true, displayAssertionHeld: false)
        #expect(policy.reconcile(now.advanced(by: .seconds(2)), snapshot, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
        #expect(policy.batteryCheckAt == nil)
    }
}

@Test func cancelsPendingCheckOnACAndReschedulesAfterNextUnplug() {
    let now = SuspendingClock().now
    var policy = Policy()
    _ = policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false)
    _ = policy.reconcile(now, batteryClosed, systemAssertionHeld: true, displayAssertionHeld: false)
    #expect(
        policy.reconcile(now.advanced(by: .seconds(1)), ac, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .setLidSleepDisabled(true)]
    )
    #expect(policy.batteryCheckAt == nil)
    let unplugged = now.advanced(by: .milliseconds(1500))
    #expect(
        policy.reconcile(unplugged, batteryClosed, systemAssertionHeld: true, displayAssertionHeld: false)
            == [.releaseSystemAssertion, .setLidSleepDisabled(false)]
    )
    #expect(policy.reconcile(now.advanced(by: .seconds(2)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(unplugged.advanced(by: .seconds(2)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false) == [.sleepNow])
}

@Test func leavesPowerdsDesktopModeOverrideInPlace() {
    let now = SuspendingClock().now
    var policy = Policy()
    var docked = acClosed
    docked.externalDisplay = true
    policy.applyCommand(.setOff, at: now, currentOnAC: true)
    #expect(policy.reconcile(now, docked, systemAssertionHeld: false, displayAssertionHeld: false) == [.setLidSleepDisabled(true)])
    #expect(!policy.effectiveAwake)
    #expect(policy.shutdown(systemAssertionHeld: false, displayAssertionHeld: false) == [.setLidSleepDisabled(true)])
    #expect(policy.reconcile(now, acClosed, systemAssertionHeld: false, displayAssertionHeld: false) == [.setLidSleepDisabled(false)])
}

@Test func shutdownReleasesAssertionsAndRestoresLidSleep() {
    let now = SuspendingClock().now
    var policy = Policy()
    #expect(policy.shutdown(systemAssertionHeld: false, displayAssertionHeld: false) == [.setLidSleepDisabled(false)])
    _ = policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false)
    #expect(policy.shutdown(systemAssertionHeld: true, displayAssertionHeld: false) == [.releaseSystemAssertion, .setLidSleepDisabled(false)])
    #expect(
        policy.shutdown(systemAssertionHeld: true, displayAssertionHeld: true)
            == [.releaseDisplayAssertion, .releaseSystemAssertion, .setLidSleepDisabled(false)]
    )
}

@Test func manualModesOverridePowerSource() {
    let now = SuspendingClock().now
    var policy = Policy()
    policy.applyCommand(.setOff, at: now, currentOnAC: true)
    #expect(policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false) == [.setLidSleepDisabled(false)])
    #expect(policy.mode == .off)
    #expect(policy.lastReason == .manual)

    _ = policy.reconcile(now, battery, systemAssertionHeld: false, displayAssertionHeld: false)
    policy.applyCommand(.setOn, at: now, currentOnAC: false)
    #expect(
        policy.reconcile(now, battery, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .setLidSleepDisabled(true)]
    )
    #expect(policy.mode == .on)
    #expect(policy.effectiveAwake)

    policy.applyCommand(.setAuto, at: now, currentOnAC: false)
    #expect(
        policy.reconcile(now, battery, systemAssertionHeld: true, displayAssertionHeld: false)
            == [.releaseSystemAssertion, .setLidSleepDisabled(false)]
    )
    #expect(policy.mode == .auto)
    #expect(!policy.effectiveAwake)
}

@Test(arguments: [true, false])
func togglesBackToThePowerSourceDefault(_ onAC: Bool) {
    let now = SuspendingClock().now
    let snapshot = onAC ? ac : battery
    var policy = Policy()
    _ = policy.reconcile(now, snapshot, systemAssertionHeld: false, displayAssertionHeld: false)
    #expect(policy.effectiveAwake == onAC)
    policy.applyCommand(.toggle, at: now, currentOnAC: onAC)
    _ = policy.reconcile(now, snapshot, systemAssertionHeld: onAC, displayAssertionHeld: false)
    #expect(policy.mode == (onAC ? .off : .on))
    #expect(policy.effectiveAwake != onAC)
    policy.applyCommand(.toggle, at: now, currentOnAC: onAC)
    _ = policy.reconcile(now, snapshot, systemAssertionHeld: !onAC, displayAssertionHeld: false)
    #expect(policy.mode == .auto)
    #expect(policy.effectiveAwake == onAC)
}

@Test func displayAwakeOnBatteryAcquiresBothAssertionsAndRespectsTheLid() {
    let now = SuspendingClock().now
    var policy = Policy()
    _ = policy.reconcile(now, battery, systemAssertionHeld: false, displayAssertionHeld: false)
    policy.applyCommand(.displayToggle, at: now, currentOnAC: false)
    #expect(
        policy.reconcile(now, battery, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .acquireDisplayAssertion, .setLidSleepDisabled(true)]
    )
    #expect(policy.mode == .on)
    #expect(policy.effectiveDisplayAwake)
    #expect(
        policy.reconcile(now, batteryClosed, systemAssertionHeld: true, displayAssertionHeld: true)
            == [.releaseDisplayAssertion, .displaySleepNow]
    )
    #expect(policy.displayRequested)
    #expect(!policy.effectiveDisplayAwake)
    #expect(policy.reconcile(now, battery, systemAssertionHeld: true, displayAssertionHeld: false) == [.acquireDisplayAssertion])

    policy.applyCommand(.displayToggle, at: now, currentOnAC: false)
    #expect(policy.reconcile(now, battery, systemAssertionHeld: true, displayAssertionHeld: true) == [.releaseDisplayAssertion])
    #expect(policy.effectiveAwake)
    #expect(!policy.effectiveDisplayAwake)
}

@Test func displayAwakeStaysOnWithTheLidClosedAndAnExternalDisplay() {
    let now = SuspendingClock().now
    var policy = Policy()
    var docked = acClosed
    docked.externalDisplay = true
    _ = policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false)
    policy.applyCommand(.displayOn, at: now, currentOnAC: true)
    #expect(policy.reconcile(now, docked, systemAssertionHeld: true, displayAssertionHeld: false) == [.acquireDisplayAssertion])
    #expect(policy.effectiveDisplayAwake)
}

@Test func displayRequestClearsWhenAutoTurnsOff() {
    let now = SuspendingClock().now
    var policy = Policy()
    _ = policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false)
    policy.applyCommand(.displayOn, at: now, currentOnAC: true)
    #expect(policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false) == [.acquireDisplayAssertion])
    #expect(
        policy.reconcile(now, battery, systemAssertionHeld: true, displayAssertionHeld: true)
            == [.releaseSystemAssertion, .releaseDisplayAssertion, .setLidSleepDisabled(false)]
    )
    #expect(!policy.displayRequested)
    #expect(policy.lastReason == .battery)
    #expect(
        policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .setLidSleepDisabled(true)]
    )
    #expect(!policy.effectiveDisplayAwake)
    #expect(policy.lastReason == .acPower)
}

@Test func batteryCutoffClearsDisplayAndRecoversAtTheHysteresisThreshold() {
    let now = SuspendingClock().now
    var policy = Policy(batteryFloorPercent: 20)
    var unplugged = battery
    unplugged.batteryPercent = 21

    policy.applyCommand(.displayOn, at: now, currentOnAC: false)
    _ = policy.reconcile(now, unplugged, systemAssertionHeld: false, displayAssertionHeld: false)
    #expect(policy.effectiveDisplayAwake)
    unplugged.batteryPercent = 20
    #expect(
        policy.reconcile(now, unplugged, systemAssertionHeld: true, displayAssertionHeld: true)
            == [.releaseSystemAssertion, .releaseDisplayAssertion, .setLidSleepDisabled(false)]
    )
    #expect(policy.mode == .on)
    #expect(policy.lowBattery)
    #expect(policy.lastReason == .lowBattery)
    #expect(!policy.displayRequested)
    #expect(policy.batteryCheckAt == now.advanced(by: .seconds(2)))

    for percent in [19, 21, 24, nil] as [Int?] {
        unplugged.batteryPercent = percent
        #expect(policy.reconcile(now, unplugged, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
        #expect(policy.lowBattery)
    }
    unplugged.batteryPercent = 25
    #expect(
        policy.reconcile(now, unplugged, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .setLidSleepDisabled(true)]
    )
    #expect(!policy.lowBattery)
    #expect(!policy.effectiveDisplayAwake)
    #expect(policy.batteryCheckAt == nil)
}

@Test func reconnectAndModeChangesClearTheCutoff() {
    let now = SuspendingClock().now
    var policy = Policy()
    var drained = battery
    drained.batteryPercent = 5
    policy.applyCommand(.on30m, at: now, currentOnAC: false)
    #expect(policy.reconcile(now, drained, systemAssertionHeld: false, displayAssertionHeld: false) == [.setLidSleepDisabled(false)])
    #expect(policy.lowBattery)
    #expect(
        policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .setLidSleepDisabled(true)]
    )
    #expect(!policy.lowBattery)
    #expect(policy.remainingMinutes(at: now) == 30)
    _ = policy.reconcile(now, drained, systemAssertionHeld: true, displayAssertionHeld: false)
    #expect(policy.lowBattery)
    policy.applyCommand(.controlOff, at: now, currentOnAC: false)
    #expect(policy.reconcile(now, drained, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.mode == .auto)
    #expect(!policy.lowBattery)
    #expect(policy.manualUntil == nil)
}

@Test func zeroBatteryFloorAndUnknownCapacityAllowManualAwake() {
    let now = SuspendingClock().now
    var drained = battery
    drained.batteryPercent = 0
    for (floor, snapshot) in [(0, drained), (15, battery)] {
        var policy = Policy(batteryFloorPercent: floor)
        policy.applyCommand(.setOn, at: now, currentOnAC: false)
        _ = policy.reconcile(now, snapshot, systemAssertionHeld: false, displayAssertionHeld: false)
        #expect(!policy.lowBattery)
        #expect(policy.effectiveAwake)
    }
}

@Test(arguments: Array(zip(
    [ControlCommand.on15m, .on30m, .on1h, .on2h, .on4h, .on8h],
    [15, 30, 60, 120, 240, 480]
)))
func timedModesRoundUpAndExpireExactlyAtTheirDeadline(_ command: ControlCommand, _ minutes: Int) {
    let now = SuspendingClock().now
    let deadline = now.advanced(by: .seconds(minutes * 60))
    var policy = Policy()
    policy.applyCommand(command, at: now, currentOnAC: true)
    _ = policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false)
    policy.applyCommand(.displayOn, at: now, currentOnAC: true)
    _ = policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false)
    #expect(policy.manualUntil == deadline)
    #expect(policy.remainingMinutes(at: now) == UInt16(minutes))
    #expect(policy.remainingMinutes(at: now.advanced(by: .milliseconds(59_999))) == UInt16(minutes))
    #expect(policy.remainingMinutes(at: now.advanced(by: .seconds(60))) == UInt16(minutes - 1))
    #expect(policy.remainingMinutes(at: deadline.advanced(by: .milliseconds(-1))) == 1)
    #expect(policy.remainingMinutes(at: deadline) == 0)
    #expect(
        policy.reconcile(deadline, ac, systemAssertionHeld: true, displayAssertionHeld: true)
            == [.releaseDisplayAssertion]
    )
    #expect(policy.mode == .auto)
    #expect(policy.manualUntil == nil)
    #expect(policy.lastReason == .timerExpired)
    #expect(policy.effectiveAwake)
    #expect(!policy.displayRequested)
}

@Test func fallingBelowTheFloorWithLidClosedRequestsDelayedSleep() {
    let now = SuspendingClock().now
    var policy = Policy()
    var unplugged = batteryClosed
    unplugged.batteryPercent = 50
    policy.applyCommand(.setOn, at: now, currentOnAC: false)
    _ = policy.reconcile(now, unplugged, systemAssertionHeld: false, displayAssertionHeld: false)
    unplugged.batteryPercent = 15
    #expect(
        policy.reconcile(now, unplugged, systemAssertionHeld: true, displayAssertionHeld: false)
            == [.releaseSystemAssertion, .setLidSleepDisabled(false)]
    )
    #expect(
        policy.reconcile(now.advanced(by: .seconds(2)), unplugged, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.sleepNow]
    )
}

@Test func displayOnPreservesTimedOverrideDuringLowBattery() {
    let now = SuspendingClock().now
    var policy = Policy(batteryFloorPercent: 15)
    var unplugged = batteryClosed
    unplugged.batteryPercent = 10
    _ = policy.reconcile(now, unplugged, systemAssertionHeld: false, displayAssertionHeld: false)

    policy.applyCommand(.on15m, at: now, currentOnAC: false)
    _ = policy.reconcile(now, unplugged, systemAssertionHeld: false, displayAssertionHeld: false)
    policy.applyCommand(.displayOn, at: now, currentOnAC: false)

    #expect(policy.mode == .on)
    #expect(policy.remainingMinutes(at: now) == 15)
}
