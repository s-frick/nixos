{ config, pkgs, ... }:

{
  imports = [
    ../../modules/commonlisp
  ];
  home.packages = with pkgs; [
    # neovim
    zed-editor-fhs
  ];

  my.graft.enable = true;

  xdg.configFile."kitty/kitty.conf".text = ''
    include ./dank-tabs.conf
    include ./dank-theme.conf

    cursor_trail 1
    cursor_trail_decay 0.1 0.4
  '';

  my.tmuxSessionizer.paths = [
    "~/git"
    "~/git/work"
    "~/git/tools"
    "~/git/monkey"
    "~/git/private"
    "~/git/learning"
  ];
}
