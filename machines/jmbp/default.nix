{...}: {
  imports = [../../services/ac-awake/module.nix];

  system.stateVersion = 5;

  nix-rosetta-builder.onDemand = true;

  services.ac-awake.enable = true;

  security.pam.services.sudo_local = {
    touchIdAuth = true;
    reattach = true;
  };

  home-manager.users.jbo.programs.zsh.sessionVariables = {
    SSH_AUTH_SOCK = "/Users/jbo/Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data/socket.ssh";
  };
}
