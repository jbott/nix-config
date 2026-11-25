# SPDX-License-Identifier: MIT OR Apache-2.0
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.services.ac-awake;
in {
  options.services.ac-awake = {
    enable = lib.mkEnableOption "keeping a plugged-in MacBook awake with the lid closed";
    pollIntervalSecs = lib.mkOption {
      type = lib.types.ints.positive;
      default = 5;
      description = "Interval in seconds between power and lid state checks.";
    };
    batteryFloorPercent = lib.mkOption {
      type = lib.types.ints.between 0 95;
      default = 15;
      description = "Battery percentage at which the daemon allows sleep on battery. Set to zero to disable.";
    };
    sleepDisplayOnLidClose = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Put the display to sleep when the lid closes.";
    };
    notifications.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Show a notification when the Mac or display starts or stops staying awake.";
    };
    logPath = lib.mkOption {
      type = lib.types.str;
      default = "/var/log/ac-awake.log";
      description = "Absolute path for the daemon's standard output and standard error.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [pkgs.ac-awake];

    # Use `command` rather than ProgramArguments so nix-darwin wraps it in
    # `wait4path /nix/store`. At boot launchd starts daemons before the Nix
    # volume mounts; a bare store path fails to spawn and launchd does not
    # retry, so the daemon never runs.
    launchd.daemons.ac-awake.command = lib.escapeShellArgs (
      [
        (lib.getExe pkgs.ac-awake)
        "daemon"
        "--poll-secs"
        (toString cfg.pollIntervalSecs)
        "--battery-floor"
        (toString cfg.batteryFloorPercent)
      ]
      ++ lib.optional (!cfg.sleepDisplayOnLidClose) "--no-display-sleep"
    );

    launchd.daemons.ac-awake.serviceConfig = {
      Label = "org.nixos.ac-awake";
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = cfg.logPath;
      StandardErrorPath = cfg.logPath;
    };

    launchd.user.agents.ac-awake-agent = {
      script = ''
        version=$(/usr/bin/sw_vers -productVersion) || exit 1
        if [ "''${version%%.*}" -lt 26 ]; then
          exit 0
        fi

        exec ${lib.escapeShellArgs (
          ["/Applications/Nix Apps/AC Awake.app/Contents/MacOS/ACAwakeAgent"]
          ++ lib.optional (!cfg.notifications.enable) "--no-notifications"
        )}
      '';

      serviceConfig = {
        Label = "org.nixos.ac-awake.agent";
        RunAtLoad = true;
        KeepAlive.SuccessfulExit = false;
        LimitLoadToSessionType = "Aqua";
      };
    };
  };
}
