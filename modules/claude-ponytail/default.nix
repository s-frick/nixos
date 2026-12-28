{ pkgs, lib, config, ... }:
let
  ponytail-src = pkgs.fetchFromGitHub {
    owner = "DietrichGebert";
    repo = "ponytail";
    rev = "14f133a35df6c6e629faaec19135c0aa79d05665";
    hash = "sha256-d1sCTXWlJdKwUk5BwWA9oWDKb+MFMjPcEmYw3LActIA=";
  };
  skills = [ "ponytail" "ponytail-audit" "ponytail-debt" "ponytail-gain" "ponytail-help" "ponytail-review" ];
  claudeDir = "${config.home.homeDirectory}/.claude";
  hooksDir = "${claudeDir}/ponytail/hooks";
  addHook = import ../claude-hooks.nix { inherit pkgs lib; } hooksDir;
in
{
  # Hooks lesen ../skills/ponytail/SKILL.md relativ zu sich selbst, daher ganzes Repo verlinken
  home.file = {
    ".agents/skills/ponytail".source = "${ponytail-src}/skills/ponytail";
    ".claude/ponytail".source = ponytail-src;
  } // lib.genAttrs (map (s: ".claude/skills/${s}") skills) (p: {
    source = "${ponytail-src}/skills/${baseNameOf p}";
  });

  home.activation.ponytail = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    settings="${claudeDir}/settings.json"

    if [ ! -f "$settings" ]; then
      echo '{}' > "$settings"
    fi

    ${addHook "SessionStart" "ponytail-activate.js"}
    ${addHook "SubagentStart" "ponytail-subagent.js"}
    ${addHook "UserPromptSubmit" "ponytail-mode-tracker.js"}
  '';
}
