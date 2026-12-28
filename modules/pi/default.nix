{ pkgs, lib, inputs, ... }:
let
  pi = inputs.pi-nix.packages.${pkgs.stdenv.hostPlatform.system}.default;
  web = import ./web.nix { inherit pkgs; };
  shell = import ./shell.nix { inherit pkgs; };
  skills = pkgs.fetchFromGitHub {
    owner = "mattpocock";
    repo = "skills";
    rev = "c00d7366b32ef2322bdf338c32962d7599c189d9";
    hash = "sha256-IGT0JCmz6BkzKH/Q0wk6eJq604C2dzI4tEoHjHcazJ4=";
  };
  selected = [
    "engineering/code-review"
    "engineering/diagnosing-bugs"
    "engineering/improve-codebase-architecture"
    "engineering/tdd"
    "engineering/to-spec"
    "engineering/to-tickets"
    "productivity/grill-me"
    "productivity/handoff"
  ];
in
{
  assertions = [{
    assertion = pi.version == "1.12.0";
    message = "Recheck MCP, Code Mode and extensions before updating Pi.";
  }];
  home.packages = [ pi ];
  programs.delta = {
    enable = true;
    enableGitIntegration = true;
    options = {
      navigate = true;
      line-numbers = true;
      side-by-side = true;
    };
  };
  programs.git.enable = true;

  home.file = lib.listToAttrs (map (path: {
    name = ".agents/skills/${baseNameOf path}";
    value.source = "${skills}/skills/${path}";
  }) selected) // {
    ".pi/agent/extensions/agentflow.ts".source = ./agentflow.ts;
    ".pi/agent/extensions/guard.ts".source = ./guard.ts;
    ".pi/agent/extensions/web.js".source = "${web}/node_modules/pi-web-access/dist/index.js";
  };

  # Pi writes settings on model changes. Preserve unrelated keys and keep auth local.
  home.activation.piSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    (
      set -e
      dir="$HOME/.pi/agent"
      file="$dir/settings.json"
      if [ -n "''${DRY_RUN_CMD:-}" ]; then exit 0; fi
      mkdir -p "$dir"
      tmp=$(mktemp "$dir/.settings.XXXXXX")
      trap 'rm -f "$tmp"' EXIT
      if [ -f "$file" ]; then cat "$file"; else echo '{}'; fi |
        ${pkgs.jq}/bin/jq -e --arg shell "${shell}" '
          .defaultProvider //= "openai-codex" |
          .shellPath = $shell |
          .defaultTools = ((.defaultTools // []) | map(select(. != "-codemode")) |
            if any(. == "codemode" or . == "+codemode") then . else . + ["+codemode"] end)
        ' > "$tmp"
      mv "$tmp" "$file"
    )
  '';
}
