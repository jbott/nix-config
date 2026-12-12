{
  config,
  lib,
  currentSystemName,
  inputs,
  modulesPath,
  pkgs,
  ...
}: {
  imports = [
    ./disko-config.nix
    ../../common/linux/zfs-impermanence.nix
    ../../services/home-assistant.nix
    ../../services/homebridge.nix
    ./homekey.nix
    ../../services/samba.nix
    ../../services/zigbee2mqtt.nix
  ];

  system.stateVersion = "25.05";

  # boot via systemd-boot
  boot.loader.systemd-boot = {
    enable = true;
    configurationLimit = 120;
  };
  boot.loader.efi.canTouchEfiVariables = true;

  # OpenZFS lets the ARC grow to nearly all of RAM by default. Cap it so memory
  # stays available for processes instead of being reclaimed under pressure.
  boot.kernelParams = ["zfs.zfs_arc_max=${toString (4 * 1024 * 1024 * 1024)}"];

  networking.hostName = currentSystemName;
  networking.hostId = "befff1e1";

  # Enable auto gc
  nix.gc.automatic = true;

  # ===== Hacky config for some HAP thing I don't want to fully codify yet ===== #
  # HAP advertising port
  networking.firewall.allowedTCPPorts = [51926];
  networking.firewall.allowedUDPPortRanges = [
    {
      from = 60000;
      to = 61000;
    }
  ];

  # Avahi to enable HAP discovery
  services.avahi.enable = true;
  services.avahi.settings.publish."disable-publishing" = false;
  services.avahi.nssmdns4 = true;
  services.avahi.nssmdns6 = true;

  # Enable linger so systemd user units start at boot
  users.users.jbo.linger = true;

  home-manager.users.jbo = {
    imports = [inputs.rex.homeManagerModules.default];
    services.rex = {
      enable = true;
      # Rex runs its own tsnet node: https://ha-rex.<tailnet>.ts.net
      tailscale = {
        enable = true;
        hostname = "ha-rex";
      };
    };
    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;
    };
  };

  # Cap jbo's user manager (Rex terminals, tmux, agents, daemons), not
  # user.slice: every login, root included, lives in user.slice, so a cap there
  # lets one runaway job lock out ssh and the console. MemoryMax, not
  # MemoryHigh: at the limit the kernel OOM-kills the biggest process instead
  # of throttling everything indefinitely. Written as raw text because
  # systemd.services would also put PATH etc. into the user manager's environment.
  systemd.units."user@1000.service" = {
    overrideStrategy = "asDropin";
    text = ''
      [Service]
      CPUQuota=250%
      MemoryMax=12G
    '';
  };

  # Keep the Home Key reader on a Python version supported by its pinned native
  # dependencies. Using the unversioned system Python broke when it moved to 3.14.
  systemd.user.services.apple-home-key-reader = lib.mkIf (!config.services.homekey-reader.enable) {
    description = "Apple Home Key Reader Service";
    after = ["network.target"];
    wantedBy = ["default.target"];

    serviceConfig = {
      Type = "simple";
      WorkingDirectory = "/home/jbo/apple-home-key-reader";
      ExecStart = "${pkgs.uv}/bin/uv run --python ${pkgs.python312.interpreter} main.py";
      UMask = "0077";
      Restart = "always";
      RestartSec = 5;
    };

    environment = {
      PYTHONUNBUFFERED = "1";
      UV_PYTHON_PREFERENCE = "only-system";
    };
  };
}
