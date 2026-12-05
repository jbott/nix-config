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

  # A backstop for all user work, including interactive tmux scopes that are
  # outside swarm.service. Swarm has its own smaller limit below.
  systemd.slices.user.sliceConfig = {
    CPUQuota = "250%";
    MemoryHigh = "8G";
    MemoryMax = "10G";
  };

  # swarm's unit lives in jbo's home directory. Add limits as a drop-in so
  # they apply without replacing its unit or release override.
  systemd.user.units."swarm.service" = {
    overrideStrategy = "asDropin";
    text = ''
      [Service]
      CPUQuota=150%
      MemoryHigh=4G
      MemoryMax=6G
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
