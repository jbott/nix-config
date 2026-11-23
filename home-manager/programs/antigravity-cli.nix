{
  config,
  pkgs,
  ...
}: let
  home = config.home.homeDirectory;
in {
  programs.antigravity-cli = {
    enable = true;
    skills = import ../agent-skills.nix {inherit pkgs;};
  };

  home.file = {
    ".gemini/AGENTS.md".source = config.lib.file.mkOutOfStoreSymlink "${home}/.codex/AGENTS.md";
    ".gemini/config/skills.json".text = builtins.toJSON {
      entries = [
        {
          path = "${home}/.claude/skills";
          include_only = ["change-review" "ptouch"];
        }
        {
          path = "${home}/.agents/skills";
          include_only = ["open-knowledge-discovery"];
        }
      ];
    };
  };
}
