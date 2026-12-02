{
  lib,
  pkgs,
  ...
}: {
  home.packages = [pkgs.jj-starship];

  programs.starship = {
    enable = true;
    settings = {
      # Explicit module list instead of $all, so language/runtime modules (and
      # any new ones a starship release adds) never render. git_* are left out
      # because jj-starship covers both jj and git repos; nix_shell because it
      # always shows "impure".
      format = lib.concatStrings [
        "$username"
        "$hostname"
        "$directory"
        "$git_state"
        "$docker_context"
        "$terraform"
        "$aws"
        "$gcloud"
        "\${custom.jj}"
        "$cmd_duration"
        "$line_break"
        "$jobs"
        "$battery"
        "$container"
        "$character"
      ];

      # Truncation to the repo root uses git discovery, which also works in jj
      # workspaces because they're colocated. 0 shows the full path elsewhere.
      directory.truncation_length = 0;

      # jj-starship is the "shell", so starship runs it directly. It exits 1
      # outside a repo, which hides the module, so no separate `when` probe
      # (a `when` string would be piped to jj-starship and run it twice).
      custom.jj = {
        when = true;
        shell = ["jj-starship"];
        format = "($output )";
      };
    };
  };
}
