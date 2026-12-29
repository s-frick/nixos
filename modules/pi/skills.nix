{ pkgs }:
let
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
builtins.listToAttrs (map (path: {
  name = baseNameOf path;
  value = "${skills}/skills/${path}";
}) selected)
