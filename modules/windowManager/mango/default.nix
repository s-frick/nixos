# modules/mango/default.nix
{ config, lib, inputs, pkgs, ... }:

let
  cfg = config.desktop.mango;
  screenshotRegion = pkgs.writeShellScriptBin "mango-screenshot-region" ''
    set -eu

    dir="''${XDG_SCREENSHOTS_DIR:-''${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots}"
    mkdir -p "$dir"

    geometry="$(${pkgs.slurp}/bin/slurp)" || exit 0
    file="$dir/$(date +%Y-%m-%d_%H-%M-%S).png"

    ${pkgs.grim}/bin/grim -g "$geometry" "$file"
    ${pkgs.libnotify}/bin/notify-send "Screenshot gespeichert" "$file" || true
  '';
  # Schaltet durch die übergebenen Layouts; aktuelles Layout nicht in der Liste -> erstes.
  cycleLayout = pkgs.writeShellScriptBin "mango-cycle-layout" ''
    cur=$(${pkgs.jq}/bin/jq -rn \
      --argjson m "$(mmsg get all-monitors)" --argjson l "$(mmsg get layouts)" \
      '($m.monitors[] | select(.active).layout_symbol) as $s | $l.layouts[] | select(.symbol == $s).name')
    next=$1
    while [ $# -gt 1 ]; do [ "$1" = "$cur" ] && next=$2 && break; shift; done
    mmsg dispatch "setlayout,$next"
  '';
in
{
  options.desktop.mango = {
    enable = lib.mkEnableOption "MangoWC (mango) compositor with NixOS + Home-Manager";

    enableGreeter = lib.mkEnableOption "Enable the DankMaterialShell greeter (greetd-based login manager)";
  };

  imports = [
    inputs.mangowc.nixosModules.mango
    inputs.dank-greeter.nixosModules.default
  ];

  config = lib.mkIf cfg.enable {
    programs.dconf.enable = true;

    # Enable CUPS to print documents.
    services.printing.enable = true;

    # Enable sound with pipewire.
    services.pulseaudio.enable = false;
    security.rtkit.enable = true;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
    };
    environment.sessionVariables = {
      NIXOS_OZONE_WL = "1";
    };

    xdg.portal = {
      enable = true;
      extraPortals = [ pkgs.xdg-desktop-portal-wlr pkgs.xdg-desktop-portal-gtk ];
      xdgOpenUsePortal = true;
      wlr.enable = true;
      wlr.settings = {
        screencast = {
          max_fps = 30;
          # Let xdpw feed valid output names to a dmenu-compatible chooser.
          # This avoids slurp output/name mismatches ("selected unknown target").
          chooser_type = "dmenu";
          chooser_cmd = "${pkgs.wofi}/bin/wofi --dmenu -p 'Share output'";
        };
      };

      config = {
        # XDG_CURRENT_DESKTOP=wlroots, daher greift common und nicht mango-portals.conf
        common = {
          "org.freedesktop.impl.portal.ScreenCast" = [ "wlr" ];
          "org.freedesktop.impl.portal.FileChooser" = [ "dfiles" ];
        };
      };
    };

    # Dateimanager (Dux Files)
    programs.dux-files = {
      enable = true;
      # shortcut: dfiles (bis mind. 2.2.1) sucht den Socket unter dem alten Namen danksearch;
      # raus, sobald upstream gefixt (Build bricht dann bei --replace-fail ab)
      package = pkgs.dux-files.overrideAttrs (old: {
        postPatch = old.postPatch + ''
          substituteInPlace core/internal/search/index.go --replace-fail '"danksearch"' '"dsearch"'
        '';
      });
      systemd.enable = true; # Daemon im Hintergrund, Fenster öffnen sofort
      portal.enable = true; # Öffnen/Speichern-Dialoge
    };
    programs.dux-search.enable = true; # Suchindex für Dux Files
    services.gvfs.enable = true; # Netzwerk-Shares (sftp, smb, webdav)
    services.udisks2.enable = true; # USB-Sticks und Laufwerke
    xdg.mime.defaultApplications = lib.genAttrs [
      "inode/directory"
      "x-scheme-handler/trash"
      "x-scheme-handler/sftp"
      "x-scheme-handler/smb"
      "application/zip"
      "application/x-tar"
      "application/gzip"
      "application/x-compressed-tar"
      "application/x-bzip2-compressed-tar"
      "application/x-xz-compressed-tar"
      "application/x-zstd-compressed-tar"
      "application/x-7z-compressed"
      "application/vnd.rar"
    ] (_: "dev.duxlabs.files.desktop");

    # Avoid startup races: xdg-desktop-portal-wlr must not be gated by
    # ConditionEnvironment=WAYLAND_DISPLAY because that variable may arrive
    # in the user manager slightly later than the service activation.
    systemd.user.services.xdg-desktop-portal-wlr.unitConfig.ConditionEnvironment = lib.mkForce "";

    fonts = {
      enableDefaultPackages = true;

      packages = with pkgs; [ 
        nerd-fonts.jetbrains-mono 
        nerd-fonts.fira-code
        inter
        material-symbols
      ];
    };

    programs.mango.enable = true;

    environment.systemPackages = with pkgs; [
      adwaita-qt
      adwaita-icon-theme
      quickshell
      foot
      sox
      wlr-randr
      grim
      slurp
      screenshotRegion
      cycleLayout

      wget
      kitty
      inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.default

      # Audio/video
      pavucontrol
      playerctl

      matugen
    ];

    programs.dms-greeter = lib.mkIf cfg.enableGreeter {
      enable = true;
      compositor.name = "mango";
      configHome = "/home/sebi";
      # Ohne eigene Config sucht mango /etc/mango/config.toml und zeigt im Greeter einen Fehler
      compositor.customConfig = ''
        xkb_rules_layout=us,de
        xkb_rules_options=grp:win_space_toggle
      '';
    };

    home-manager.users.sebi.imports = [
      inputs.mangowc.hmModules.mango
      inputs.dankMaterialShell.homeModules.dank-material-shell

      ({ ... }: {
        wayland.windowManager.mango = {
          enable = true;
          extraConfig = ''
                    # DMS-eigene Layer-/Window-Rules (generiert). Steht oben, damit
                    # Nix-Werte weiter unten (gaps, border) gewinnen.
                    source_optional=./dms/layout.conf
                    source_optional=./dms/windowrules.conf

                    # Window effect
                    blur=1
                    blur_layer=0
                    blur_optimized=1
                    blur_params_num_passes = 2
                    blur_params_radius = 5
                    blur_params_noise = 0.02
                    blur_params_brightness = 0.9
                    blur_params_contrast = 0.9
                    blur_params_saturation = 1.2
  
                    shadows = 1
                    layer_shadows = 0
                    shadow_only_floating = 1
                    shadows_size = 10
                    shadows_blur = 15
                    shadows_position_x = 0
                    shadows_position_y = 0
                    shadows_color= 0x0000ff
  
                    border_radius=16
                    no_radius_when_single=0
                    focused_opacity=0.96
                    unfocused_opacity=0.85
  
                    # Animation Configuration(support type:zoom,slide)
                    # tag_animation_direction: 0-horizontal,1-vertical
                    animations=1
                    layer_animations=1
                    animation_type_open=slide
                    animation_type_close=slide
                    animation_fade_in=1
                    animation_fade_out=1
                    tag_animation_direction=1
                    zoom_initial_ratio=0.3
                    zoom_end_ratio=0.8
                    fade_in_begin_opacity=0.5
                    fade_out_begin_opacity=0.85
                    animation_duration_move=500
                    animation_duration_open=400
                    animation_duration_tag=350
                    animation_duration_close=800
                    animation_duration_focus=0
                    animation_curve_open=0.46,1.0,0.29,1
                    animation_curve_move=0.46,1.0,0.29,1
                    animation_curve_tag=0.46,1.0,0.29,1
                    animation_curve_close=0.08,0.92,0,1
                    animation_curve_focus=0.46,1.0,0.29,1
  
                    # Master-Stack Layout Setting
                    new_is_master=1
                    default_master_factor=0.65
                    default_master_count=1
                    smart_gaps=0
  
                    # Overview Setting
                    hotarea_size=10
                    enable_hotarea=1
                    overview_gap_inner=5
                    overview_gap_outer=30
  
                    # Misc
                    no_border_when_single=0
                    axis_bind_apply_timeout=100
                    focus_on_activate=1
                    sloppy_focus=1
                    warp_cursor=1
                    focus_cross_monitor=0
                    focus_cross_tag=0
                    enable_floating_snap=0
                    snap_distance=30
                    cursor_size=24
                    drag_tile_to_tile=1
  
                    # keyboard
                    repeat_rate=25
                    repeat_delay=600
                    numlock_on=0
                    xkb_rules_layout=us,de
                    xkb_rules_options=grp:win_space_toggle
  
                    # Trackpad
                    # need relogin to make it apply
                    disable_trackpad=0
                    tap_to_click=1
                    tap_and_drag=1
                    drag_lock=1
                    trackpad_natural_scrolling=0
                    trackpad_disable_while_typing=1
                    trackpad_left_handed=0
                    trackpad_middle_button_emulation=0
                    swipe_min_threshold=1
  
                    # mouse
                    # need relogin to make it apply
                    mouse_natural_scrolling=0
  
                    # Appearance - Catppuccin inspired colors
                    gap_inner_horizontal=5
                    gap_inner_vertical=5
                    gap_outer_horizontal=10
                    gap_outer_vertical=10
                    scratchpad_width_ratio=0.8
                    scratchpad_height_ratio=0.9
                    border_px=4
                    root_color=0x1e1e2eff
                    border_color=0x313244ff
                    focus_color=0x89b4faff
                    maximized_screen_color=0x45475aff
                    urgent_color=0xf38ba8ff
                    scratchpad_color=0x585b70ff
                    global_color=0xb4befe
                    overlay_color=0xa6adc8ff
                    # Matugen-Farben aus DMS überschreiben die statischen Fallbacks oben
                    source_optional=./dms/colors.conf
  
                    # layout support:
                    # genutzt: tile,right_tile,center_tile,grid,monocle
                    tag_rule=id:1,layout_name:tile
                    tag_rule=id:2,layout_name:tile
                    tag_rule=id:3,layout_name:tile
                    tag_rule=id:4,layout_name:tile
                    tag_rule=id:5,layout_name:tile
  
                    tag_rule=id:6,monitor_name:DVI-D-1,layout_name:tile
                    tag_rule=id:7,monitor_name:DVI-D-1,layout_name:tile
                    tag_rule=id:8,monitor_name:DVI-D-1,layout_name:tile
                    tag_rule=id:9,monitor_name:DVI-D-1,layout_name:tile
  
                    # Key Bindings
                    # key name refer to `xev` or `wev` command output,
                    # mod keys name: super,ctrl,alt,shift,none
  
                    # reload config
                    bind=SUPER,r,reload_config
  
                    # menu and terminal
                    bind=SUPER,Return,spawn,kitty
                    bind=SUPER+SHIFT,f,spawn,zen-beta
                    bind=SUPER,d,spawn,dms ipc call spotlight open
                    bind=SUPER,e,spawn,dfiles show
                    bind=SUPER+SHIFT,s,spawn,mango-screenshot-region
  
                    # monitor switch
                    bind=alt+shift,h,focusmon,left
                    bind=alt+shift,l,focusmon,right
                    bind=SUPER+Alt,h,tagmon,left
                    bind=SUPER+Alt,l,tagmon,right
  
                    # exit
                    bind=SUPER+SHIFT,e,quit
                    bind=SUPER+SHIFT,q,killclient
  
                    # switch window focus
                    bind=SUPER,Tab,focusstack,next
                    bind=SUPER,h,focusdir,left
                    bind=SUPER,l,focusdir,right
                    bind=SUPER,k,focusdir,up
                    bind=SUPER,j,focusdir,down
  
                    # swap window
                    bind=SUPER+SHIFT,h,exchange_client,left
                    bind=SUPER+SHIFT,l,exchange_client,right
                    bind=SUPER+SHIFT,k,exchange_client,up
                    bind=SUPER+SHIFT,j,exchange_client,down
  
                    # switch window status
                    # bind=SUPER,g,toggleglobal
                    bind=SUPER,o,toggleoverview
                    bind=SUPER,m,togglefloating
                    bind=SUPER+SHIFT,m,togglemaximizescreen
                    bind=SUPER,f,togglefullscreen
                    bind=SUPER,u,toggle_scratchpad
                    bind=SUPER,i,minimized
                    bind=SUPER+SHIFT,I,restore_minimized
  
                    # switch layout: t/g schalten durch Gruppen, c/v/s setzen direkt
                    bind=SUPER,t,spawn,mango-cycle-layout tile right_tile center_tile
                    bind=SUPER,g,spawn,mango-cycle-layout grid monocle
                    bind=SUPER,c,setlayout,center_tile
                    bind=SUPER,v,setlayout,tile
                    bind=SUPER,s,setlayout,grid
  
                    # tag switch
                    bind=SUPER,Left,viewtoleft,0
                    bind=SUPER,Right,viewtoright,0
                    bind=SUPER+CTRL,Left,tagtoleft,0
                    bind=SUPER+CTRL,Right,tagtoright,0
  
                    bind=SUPER,1,view,1,0
                    bind=SUPER,2,view,2,0
                    bind=SUPER,3,view,3,0
                    bind=SUPER,4,view,4,0
                    bind=SUPER,5,view,5,0
                    bind=SUPER,6,view,6,0
                    bind=SUPER,7,view,7,0
                    bind=SUPER,8,view,8,0
                    bind=SUPER,9,view,9,0
  
                    # tag: move client to the tag and focus it
                    bind=SUPER+SHIFT,1,tag,1,0
                    bind=SUPER+SHIFT,2,tag,2,0
                    bind=SUPER+SHIFT,3,tag,3,0
                    bind=SUPER+SHIFT,4,tag,4,0
                    bind=SUPER+SHIFT,5,tag,5,0
                    bind=SUPER+SHIFT,6,tag,6,0
                    bind=SUPER+SHIFT,7,tag,7,0
                    bind=SUPER+SHIFT,8,tag,8,0
                    bind=SUPER+SHIFT,9,tag,9,0
  
                    # gaps
                    bind=SUPER+SHIFT,x,incgaps,5
                    bind=SUPER+SHIFT,z,incgaps,-5
                    bind=SUPER+SHIFT,r,togglegaps
  
                    # Mouse Button Bindings
                    mousebind=SUPER,btn_left,moveresize,curmove
                    mousebind=SUPER,btn_right,moveresize,curresize
                    mousebind=SUPER+CTRL,btn_right,killclient
                    mousebind=SUPER+SHIFT,btn_middle,togglemaximizescreen,0
                    mousebind=SUPER+SHIFT,btn_left,toggleoverview,1
                    mousebind=SUPER+SHIFT,btn_right,killclient,0
  
                    # Environment variables
                    env=XCURSOR_SIZE,24
                    env=XCURSOR_THEME,Adwaita-dark
                    env=XDG_SESSION_TYPE,wayland
                    env=XDG_CURRENT_DESKTOP,wlroots

                    # Additional environment variables for theming
                    env=GTK_THEME,Adwaita-dark
                    env=ICON_THEME,Adwaita-dark
          '';

          # und dein autostart.sh Pendant
          autostart_sh = ''
                    set -e

                    # Ensure portal services see the real Wayland socket in the user systemd env
                    export XDG_SESSION_TYPE=wayland
                    export XDG_CURRENT_DESKTOP=wlroots
                    if [ -z "''${XDG_RUNTIME_DIR:-}" ]; then
                      export XDG_RUNTIME_DIR="/run/user/$(id -u)"
                    fi
                    for _ in $(seq 1 30); do
                      if [ -z "''${WAYLAND_DISPLAY:-}" ] && [ -n "''${XDG_RUNTIME_DIR:-}" ]; then
                        WAYLAND_DISPLAY="$(ls "''${XDG_RUNTIME_DIR}"/wayland-* 2>/dev/null | head -n1 | xargs -r basename || true)"
                        export WAYLAND_DISPLAY
                      fi
                      if [ -n "''${WAYLAND_DISPLAY:-}" ] && [ -S "''${XDG_RUNTIME_DIR}/''${WAYLAND_DISPLAY}" ]; then
                        break
                      fi
                      sleep 0.5
                    done

                    if [ -n "''${WAYLAND_DISPLAY:-}" ] && [ -S "''${XDG_RUNTIME_DIR}/''${WAYLAND_DISPLAY}" ]; then
                      dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_SESSION_TYPE XDG_CURRENT_DESKTOP XDG_RUNTIME_DIR || true
                      systemctl --user import-environment WAYLAND_DISPLAY XDG_SESSION_TYPE XDG_CURRENT_DESKTOP XDG_RUNTIME_DIR || true
                    fi

                    # Delay and retries for monitor setup: outputs may appear late after login.
                    # First prefer known connector names, then fall back to the first two detected outputs.
                    sleep 1
                    layout_applied=0
                    for _ in $(seq 1 45); do
                      outputs="$(wlr-randr 2>/dev/null || true)"
                      if printf '%s\n' "$outputs" | grep -q '^HDMI-A-1 ' && printf '%s\n' "$outputs" | grep -q '^DVI-D-1 '; then
                        if wlr-randr --output HDMI-A-1 --output DVI-D-1 --right-of HDMI-A-1; then
                          layout_applied=1
                          break
                        fi
                      fi
                      sleep 1
                    done

                    if [ "$layout_applied" -ne 1 ]; then
                      detected_outputs="$(wlr-randr 2>/dev/null | awk '/^[A-Za-z0-9-]+ / { print $1 }' | tr '\n' ' ' || true)"
                      set -- $detected_outputs
                      if [ "$#" -ge 2 ]; then
                        wlr-randr --output "$1" --output "$2" --right-of "$1" || true
                      fi
                    fi

                    # Restart portals after outputs are visible and layout settled,
                    # otherwise xdg-desktop-portal-wlr can start too early and fail
                    # later with "wlroots: no output found" during share selection.
                    if wlr-randr 2>/dev/null | grep -q '^[A-Za-z0-9-]\+ '; then
                      systemctl --user restart xdg-desktop-portal-wlr.service || true
                      systemctl --user restart xdg-desktop-portal.service || true
                    fi
                    
          '';
        };

        gtk = {
          enable = true;
          theme = {
            name = "Adwaita-dark";
            package = pkgs.gnome-themes-extra;
          };
          gtk4.theme = {
            name = "Adwaita-dark";
            package = pkgs.gnome-themes-extra;
          };
          iconTheme = {
            name = "Adwaita";
            package = pkgs.gnome-themes-extra;
          };
        };

        qt = {
          enable = true;
          platformTheme.name = "Adwaita-Dark";
        };

        programs.dank-material-shell = {
          enable = true;
          #quickshell.package = pkgs.quickshell;
          systemd = {
            enable = true;             # Systemd service for auto-start
            restartIfChanged = true;   # Auto-restart dms.service when dank-material-shell changes
          };
          
          # Core features
          enableSystemMonitoring = true;     # System monitoring widgets (dgop)
          # enableClipboard = true;            # Clipboard history manager
          enableVPN = true;                  # VPN management widget
          # enableBrightnessControl = true;    # Backlight/brightness controls
          # enableColorPicker = true;          # Color picker tool
          enableDynamicTheming = true;       # Wallpaper-based theming (matugen)
          enableAudioWavelength = true;      # Audio visualizer (cava)
          enableCalendarEvents = true;       # Calendar integration (khal)
          # enableSystemSound = true;          # System sound effects
        };
      })
    ];
  };
}
