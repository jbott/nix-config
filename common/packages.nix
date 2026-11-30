{
  pkgs,
  lib,
  ...
}: let
  docker-compose = pkgs.writeShellScriptBin "docker-compose" "exec ${pkgs.docker-client}/bin/docker compose \"\$@\"";
  docker-credential-glab = pkgs.writeShellScriptBin "docker-credential-glab" "exec ${pkgs.glab}/bin/glab auth docker-helper \"\$@\"";
in {
  environment.systemPackages = with pkgs; [
    # keep-sorted start
    btop
    ccusage
    claude-code
    dd-cli
    difftastic
    docker-buildx
    docker-compose
    docker-credential-glab
    dotslash
    fast-nix-gc
    fastmod
    fd
    fzf
    gh
    git
    glab-jj
    herdr-core
    htop
    jj-hunk-tool
    jjui
    jjw
    jq
    jujutsu
    just
    kubectl
    minicom
    mosh
    mtr
    neovim
    nmap
    nvd
    poppler-utils
    python3
    rclone
    ripgrep
    rust-analyzer
    rustfmt
    starship
    tmux
    tree
    uhubctl
    uv
    vimv
    watch
    watchexec
    wget
    yq
    yubikey-manager
    zsh
    # keep-sorted end
  ];
}
