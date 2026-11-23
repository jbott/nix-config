{
  currentSystemName,
  pkgs,
  ...
}: {
  # Use the system's pkgs (with overlays) instead of home-manager's own instance
  home-manager.useGlobalPkgs = true;

  home-manager.users.jbo = {
    home.stateVersion = "26.05";

    # Pass the extra args to all home-manager modules too
    _module.args = {inherit currentSystemName;};

    imports =
      [
        ./programs/antigravity-cli.nix
        ./programs/atuin.nix
        ./programs/claude-code
        ./programs/codex.nix
        ./programs/dircolors.nix
        ./programs/direnv.nix
        ./programs/git.nix
        ./programs/jujutsu.nix
        ./programs/less.nix
        ./programs/neovim.nix
        ./programs/starship.nix
        ./programs/tmux
        ./programs/zed
        ./programs/zoxide.nix
        ./programs/zsh.nix
      ]
      ++ (pkgs.lib.optionals pkgs.stdenv.hostPlatform.isDarwin [
        ./darwin/colima
        ./programs/ghostty.nix
        ./programs/herdr-app
      ]);

    home.packages = [
      pkgs._1password-cli
      # yolo carries runtime data files, so it's packaged separately in the
      # overlay (pkgs.yolo) rather than symlinked through the buildEnv below.
      pkgs.yolo
      (pkgs.buildEnv {
        name = "home-manager-scripts";
        # Pull in all of the files under the scripts directory.
        # The bin/ folder is load-bearing because nix expects all binaries that
        # should be on PATH to be in the bin folder of a derivation (I think
        # those are the right words, but someone needs to make a nix
        # dictionary).
        paths = [./scripts];
      })
    ];
  };
}
