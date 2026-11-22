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
