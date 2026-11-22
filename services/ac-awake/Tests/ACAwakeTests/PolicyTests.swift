import ACAwakeIPC
import Testing
@testable import ACAwake

private let ac = Snapshot(onAC: true, sleepDisabled: true, lidClosed: false, lidCausesSleep: true)
private let battery = Snapshot(onAC: false, sleepDisabled: false, lidClosed: false, lidCausesSleep: true)
private let acClosed = Snapshot(onAC: true, sleepDisabled: true, lidClosed: true, lidCausesSleep: true)
private let batteryClosed = Snapshot(onAC: false, sleepDisabled: false, lidClosed: true, lidCausesSleep: true)

@Test func holdsAssertionAndDisablesSleepOnAC() {
    let now = SuspendingClock().now
    var policy = Policy()
    var overridden = ac
    overridden.sleepDisabled = false
    #expect(policy.reconcile(now, battery, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now, overridden, systemAssertionHeld: false, displayAssertionHeld: false) == [.acquireSystemAssertion, .setSleepDisabled(true)])
    #expect(policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    #expect(policy.batteryCheckAt == nil)
}

@Test func releasesAssertionAndEnablesSleepOnBattery() {
    let now = SuspendingClock().now
    var policy = Policy()
    var overridden = battery
    overridden.sleepDisabled = true
    #expect(policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false) == [.acquireSystemAssertion])
    #expect(policy.reconcile(now, overridden, systemAssertionHeld: true, displayAssertionHeld: false) == [.releaseSystemAssertion, .setSleepDisabled(false)])
    let deadline = now.advanced(by: .seconds(2))
    #expect(policy.batteryCheckAt == deadline)
    #expect(policy.reconcile(deadline, battery, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.batteryCheckAt == nil)
}

@Test func onlySleepsDisplayOncePerLidCloseOnAC() {
    let now = SuspendingClock().now
    var policy = Policy()
    #expect(policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now, acClosed, systemAssertionHeld: true, displayAssertionHeld: false) == [.displaySleepNow])
    #expect(policy.reconcile(now, acClosed, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now, acClosed, systemAssertionHeld: true, displayAssertionHeld: false) == [.displaySleepNow])
}

@Test func skipsDisplaySleepWhenLidDoesNotCauseSleepOrOptionDisabled() {
    let now = SuspendingClock().now
    for (noDisplaySleep, lidCausesSleep) in [(true, true), (false, false), (false, nil)] {
        var policy = Policy(noDisplaySleep: noDisplaySleep)
        var closed = acClosed
        closed.lidCausesSleep = lidCausesSleep
        #expect(policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
        #expect(policy.reconcile(now, closed, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    }
}

@Test func skipsDisplaySleepWhenPluggingInAnAlreadyClosedLid() {
    let now = SuspendingClock().now
    var policy = Policy()
    #expect(policy.reconcile(now, batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now, acClosed, systemAssertionHeld: false, displayAssertionHeld: false) == [.acquireSystemAssertion])
}

@Test func sleepsOnceTwoSecondsAfterUnpluggingWithLidClosed() {
    let now = SuspendingClock().now
    var policy = Policy(noDisplaySleep: true)
    _ = policy.reconcile(now, acClosed, systemAssertionHeld: true, displayAssertionHeld: false)
    #expect(policy.reconcile(now, batteryClosed, systemAssertionHeld: true, displayAssertionHeld: false) == [.releaseSystemAssertion])
    #expect(policy.reconcile(now.advanced(by: .milliseconds(1999)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now.advanced(by: .seconds(2)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false) == [.sleepNow])
    #expect(policy.reconcile(now.advanced(by: .seconds(3)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
}

@Test func usesLidStateAtTheBatteryCheck() {
    let now = SuspendingClock().now
    let snapshots = [
        battery,
        Snapshot(onAC: false, sleepDisabled: false, lidClosed: true, lidCausesSleep: false),
        Snapshot(onAC: false, sleepDisabled: false, lidClosed: nil, lidCausesSleep: true),
    ]
    for snapshot in snapshots {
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
    #expect(policy.reconcile(now.advanced(by: .seconds(1)), ac, systemAssertionHeld: false, displayAssertionHeld: false) == [.acquireSystemAssertion])
    #expect(policy.batteryCheckAt == nil)
    let unplugged = now.advanced(by: .milliseconds(1500))
    #expect(policy.reconcile(unplugged, batteryClosed, systemAssertionHeld: true, displayAssertionHeld: false) == [.releaseSystemAssertion])
    #expect(policy.reconcile(now.advanced(by: .seconds(2)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(unplugged.advanced(by: .seconds(2)), batteryClosed, systemAssertionHeld: false, displayAssertionHeld: false) == [.sleepNow])
}

@Test func limitsOverrideRestoresInARollingWindowOnACAndBattery() {
    for (correct, held) in [(ac, true), (battery, false)] {
        let now = SuspendingClock().now
        var policy = Policy()
        var overridden = correct
        overridden.sleepDisabled = !correct.onAC
        let restore = Action.setSleepDisabled(correct.onAC)
        #expect(policy.reconcile(now, correct, systemAssertionHeld: held, displayAssertionHeld: false).isEmpty)
        for seconds in 0..<5 {
            #expect(policy.reconcile(now.advanced(by: .seconds(seconds)), overridden, systemAssertionHeld: held, displayAssertionHeld: false) == [restore])
        }
        #expect(policy.reconcile(now.advanced(by: .seconds(9)), overridden, systemAssertionHeld: held, displayAssertionHeld: false).isEmpty)
        #expect(policy.reconcile(now.advanced(by: .seconds(10)), overridden, systemAssertionHeld: held, displayAssertionHeld: false) == [restore])
        #expect(policy.reconcile(now.advanced(by: .milliseconds(10_999)), overridden, systemAssertionHeld: held, displayAssertionHeld: false).isEmpty)
    }
}

@Test func powerTransitionsAndShutdownStillWorkWhenRateLimited() {
    let now = SuspendingClock().now
    var policy = Policy()
    var overriddenAC = ac
    overriddenAC.sleepDisabled = false
    var overriddenBattery = battery
    overriddenBattery.sleepDisabled = true
    #expect(policy.reconcile(now, overriddenAC, systemAssertionHeld: true, displayAssertionHeld: false) == [.setSleepDisabled(true)])
    for _ in 0..<5 {
        #expect(policy.reconcile(now, overriddenAC, systemAssertionHeld: true, displayAssertionHeld: false) == [.setSleepDisabled(true)])
    }
    #expect(policy.reconcile(now, overriddenAC, systemAssertionHeld: true, displayAssertionHeld: false).isEmpty)
    #expect(policy.reconcile(now, overriddenBattery, systemAssertionHeld: true, displayAssertionHeld: false) == [.releaseSystemAssertion, .setSleepDisabled(false)])
    #expect(Policy.shutdown(systemAssertionHeld: true, displayAssertionHeld: false) == [.releaseSystemAssertion, .setSleepDisabled(false)])
    #expect(
        Policy.shutdown(systemAssertionHeld: true, displayAssertionHeld: true)
            == [.releaseDisplayAssertion, .releaseSystemAssertion, .setSleepDisabled(false)]
    )
    #expect(Policy.shutdown(systemAssertionHeld: false, displayAssertionHeld: false) == [.setSleepDisabled(false)])
}

@Test func manualModesOverridePowerSource() {
    let now = SuspendingClock().now
    var policy = Policy()
    policy.applyCommand(.setOff, at: now, currentOnAC: true)
    #expect(policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false) == [.setSleepDisabled(false)])
    #expect(policy.mode == .off)
    #expect(policy.lastReason == .manual)

    _ = policy.reconcile(now, battery, systemAssertionHeld: false, displayAssertionHeld: false)
    policy.applyCommand(.setOn, at: now, currentOnAC: false)
    #expect(
        policy.reconcile(now, battery, systemAssertionHeld: false, displayAssertionHeld: false)
            == [.acquireSystemAssertion, .setSleepDisabled(true)]
    )
    #expect(policy.mode == .on)
    #expect(policy.effectiveAwake)

    policy.applyCommand(.setAuto, at: now, currentOnAC: false)
    #expect(policy.reconcile(now, battery, systemAssertionHeld: true, displayAssertionHeld: false) == [.releaseSystemAssertion])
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
            == [.acquireSystemAssertion, .acquireDisplayAssertion, .setSleepDisabled(true)]
    )
    #expect(policy.mode == .on)
    #expect(policy.effectiveDisplayAwake)
    var closed = batteryClosed
    closed.sleepDisabled = true
    #expect(
        policy.reconcile(now, closed, systemAssertionHeld: true, displayAssertionHeld: true)
            == [.releaseDisplayAssertion, .displaySleepNow]
    )
    #expect(policy.displayRequested)
    #expect(!policy.effectiveDisplayAwake)
    closed.lidCausesSleep = false
    #expect(policy.reconcile(now, closed, systemAssertionHeld: true, displayAssertionHeld: false) == [.acquireDisplayAssertion])

    policy.applyCommand(.displayToggle, at: now, currentOnAC: false)
    #expect(policy.reconcile(now, closed, systemAssertionHeld: true, displayAssertionHeld: true) == [.releaseDisplayAssertion])
    #expect(policy.effectiveAwake)
    #expect(!policy.effectiveDisplayAwake)
}

@Test func displayRequestClearsWhenAutoTurnsOff() {
    let now = SuspendingClock().now
    var policy = Policy()
    _ = policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false)
    policy.applyCommand(.displayOn, at: now, currentOnAC: true)
    #expect(policy.reconcile(now, ac, systemAssertionHeld: true, displayAssertionHeld: false) == [.acquireDisplayAssertion])
    #expect(
        policy.reconcile(now, battery, systemAssertionHeld: true, displayAssertionHeld: true)
            == [.releaseSystemAssertion, .releaseDisplayAssertion]
    )
    #expect(!policy.displayRequested)
    #expect(policy.lastReason == .battery)
    #expect(policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false) == [.acquireSystemAssertion])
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
            == [.releaseSystemAssertion, .releaseDisplayAssertion]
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
            == [.acquireSystemAssertion, .setSleepDisabled(true)]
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
    #expect(policy.reconcile(now, drained, systemAssertionHeld: false, displayAssertionHeld: false).isEmpty)
    #expect(policy.lowBattery)
    #expect(policy.reconcile(now, ac, systemAssertionHeld: false, displayAssertionHeld: false) == [.acquireSystemAssertion])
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
    unplugged.sleepDisabled = true
    #expect(
        policy.reconcile(now, unplugged, systemAssertionHeld: true, displayAssertionHeld: false)
            == [.releaseSystemAssertion, .setSleepDisabled(false)]
    )
    unplugged.sleepDisabled = false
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
