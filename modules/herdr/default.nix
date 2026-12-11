{ pkgs, ... }:
let
  # popups/panes start wherever herdr decides; pin them to the active pane's cwd
  inCwd = cmd: ''cd "''${HERDR_ACTIVE_PANE_CWD:-$HOME}" && exec ${cmd}'';
  popup = key: command: {
    inherit key command;
    type = "popup";
    width = "90%";
    height = "90%";
  };
  pane = key: command: {
    inherit key command;
    type = "pane";
  };
in
{
  home.packages = [ pkgs.herdr ];

  # Keybinds mirror programs.tmux in ../common/home-common.nix
  xdg.configFile."herdr/config.toml".source = (pkgs.formats.toml { }).generate "herdr-config.toml" {
    onboarding = false;
    update.version_check = false; # nix owns the version

    keys = {
      prefix = "ctrl+space";

      # tmux defaults
      detach = "prefix+d";
      rename_tab = "prefix+comma";
      close_tab = "prefix+ampersand";
      rename_workspace = "prefix+$";
      split_vertical = "prefix+%";
      split_horizontal = [ "prefix+\"" "prefix+minus" ];

      # own tmux binds
      reload_config = "prefix+r";
      resize_mode = "prefix+shift+r";
      goto = [ "prefix+f" "prefix+shift+a" ]; # sessionizer / agent-pick
      next_agent = "prefix+a"; # agent-next
      workspace_picker = [ "prefix+w" "prefix+shift+s" ]; # tk ls / session-switcher
      new_worktree = "prefix+shift+w"; # tk new
      remove_worktree = "prefix+shift+d"; # tk done
      resize_pane_left = "alt+h";
      resize_pane_down = "alt+j";
      resize_pane_up = "alt+k";
      resize_pane_right = "alt+l";

      # herdr defaults that had to move out of the way
      new_workspace = "prefix+ctrl+n";
      close_workspace = "prefix+ctrl+d";
      edit_scrollback = "prefix+shift+e";

      command = [
        (popup "prefix+g" (inCwd "lazygit"))
        (popup "prefix+t" (inCwd "zsh"))
        (pane "prefix+shift+g" (inCwd "lazygit"))
        (pane "prefix+shift+n" "nvim ~/git/zettelkasten/log.md")
        (pane "prefix+shift+c" "nvim ~/git/configs/nixos/flake.nix")
        (pane "prefix+e" (inCwd "ranger"))
      ];
    };
  };
}
