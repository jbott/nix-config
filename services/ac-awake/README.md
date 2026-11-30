# ac-awake

`ac-awake` keeps a Mac awake on AC power by default and lets you override sleep
from the command line or Control Center. Enable it with
`services.ac-awake.enable = true;` on Apple silicon running macOS 26 or later.

## Command line

```sh
ac-awake status
ac-awake auto
ac-awake on
ac-awake on 1h --display
ac-awake off
ac-awake toggle
ac-awake display on
ac-awake display off
ac-awake display toggle
ac-awake daemon --dry-run
```

`auto` keeps the Mac awake on AC and restores sleep on battery. `on` also keeps
it awake on battery until the battery reaches `services.ac-awake.batteryFloorPercent`
(15% by default). Add `15m`, `30m`, `1h`, `2h`, `4h`, or `8h` to return to `auto`
after a timer. `off` restores normal sleep. Turning on `display` also keeps the
Mac awake if it was allowing sleep. The control commands and `--dry-run` work
without `sudo`.

## How it keeps the Mac awake

The daemon holds a `PreventUserIdleSystemSleep` assertion and sets the kernel's
clamshell sleep control (`kPMSetClamshellSleepState` on `IOPMrootDomain`), the
same switch powerd uses when an external display is attached. It does not use
`pmset disablesleep`. That flag is saved across reboots and blocks every kind of
sleep, including low-battery sleep, so a crashed or missing daemon left the Mac
unable to sleep at all. The daemon clears that flag at startup if it is set.

The clamshell control is only kept in kernel memory, so a reboot clears it, and
it never blocks low-battery, Apple menu, or power button sleep. Clearing it with
the lid closed makes macOS sleep immediately. Restarting the daemon with the lid
closed and no external display connected therefore puts the Mac to sleep.
powerd can also clear the control, so the daemon sets it again on every check.
If powerd clears it while the lid is closed, the Mac sleeps before the daemon can
set it again.

## Control Center

After login, open Control Center, choose Edit Controls, and add **Keep Awake**
and **Display Awake** from **AC Awake**. The background agent updates both
controls when power or CLI settings change.

AC Awake asks for notification permission on first launch. It shows a brief
banner when the Mac or display starts or stops staying awake. Set
`services.ac-awake.notifications.enable = false;` to disable these banners.

## Logs

```sh
log show --predicate 'subsystem == "org.nixos.ac-awake"'
```

The root launchd daemon also writes to `/var/log/ac-awake.log` by default.
