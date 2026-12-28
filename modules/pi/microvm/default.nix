{ pkgs, inputs, system, workspaceFS ? false, storeFS ? false }:
let
  pi = inputs.pi-nix.packages.${system}.default;
  agent = pkgs.writeShellApplication {
    name = "pi-agent";
    runtimeInputs = [ pkgs.git pkgs.tmux pi ];
    text = ''
      tmuxConfig=${pkgs.writeText "pi-guest.tmux.conf" ''
        unbind C-b
        set -g prefix C-g
        bind C-g send-prefix
        set -s extended-keys on
        set -g default-terminal tmux-256color
      ''}
      ${builtins.readFile ./agent.sh}
    '';
  };
  guest = inputs.nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      inputs.microvm.nixosModules.microvm
      ({ ... }: {
        system.stateVersion = "26.11";
        networking.hostName = "pi-guest";
        microvm = {
          hypervisor = "qemu";
          socket = null;
          mem = 3072;
          vcpu = 2;
          shares = [
            {
              source = "/nix/store";
              tag = "store";
              proto = if storeFS then "virtiofs" else "9p";
              socket = "store.sock";
              mountPoint = "/nix/.ro-store";
              readOnly = true;
            }
            {
              source = ".";
              tag = "workspace";
              proto = if workspaceFS then "virtiofs" else "9p";
              socket = "workspace.sock";
              mountPoint = "/workspace";
            }
          ];
        };
        boot.initrd.kernelModules = [ "qemu_fw_cfg" ];
        boot.kernelParams = [ "quiet" "systemd.show_status=false" ];
        users.users.pi = { isNormalUser = true; uid = 1000; };
        users.mutableUsers = false;
        users.allowNoPasswordLogin = true;
        security.sudo.enable = false;
        systemd.services."serial-getty@ttyS0".enable = false;
        systemd.services.pi = {
          wantedBy = [ "multi-user.target" ];
          after = [ "systemd-user-sessions.service" ];
          path = [ pi agent pkgs.tmux pkgs.git pkgs.ripgrep pkgs.fd pkgs.jq pkgs.bashInteractive ];
          environment.TERM = "xterm-256color";
          # QEMU exits on guest reboot (-no-reboot).
          unitConfig = {
            SuccessAction = "reboot";
            FailureAction = "reboot";
          };
          serviceConfig = {
            User = "pi";
            WorkingDirectory = "/workspace";
            StandardInput = "tty-force";
            StandardOutput = "tty";
            StandardError = "tty";
            TTYPath = "/dev/ttyS0";
            ImportCredential = "pi.*";
          };
          script = ''
            export PATH="$PATH:/run/current-system/sw/bin"
            args="$CREDENTIALS_DIRECTORY"
            if [[ -f "$args/pi.path" ]]; then
              export PATH="$PATH:$(cat "$args/pi.path")"
            fi
            if [[ -f "$args/pi.smoke" ]]; then
              set -eu
              [[ "$(id -u)" == 1000 && "$(pi --version)" == "${pi.version}" ]]
              [[ -z "''${PI_HOST_CANARY:-}" && ! -S /nix/var/nix/daemon-socket/socket ]]
              [[ "$(ls /sys/class/net)" == lo ]]
              [[ ! -w /nix/store ]]
              [[ "$(cat input)" == pi-test ]]
              echo pi-ok > output
              echo PI_MICROVM_OK
              exit
            fi
            echo "Parallel agents: pi-agent start NAME | pi-agent attach NAME | pi-agent list"
            echo "Pi MicroVM | pi starts the agent | exit shuts down the guest"
            exec bash --noprofile --norc -i
          '';
        };
      })
    ];
  };
in
pkgs.writeShellApplication {
  name = "pi-microvm";
  text = ''
    virtiofsd=${pkgs.virtiofsd}/bin/virtiofsd
    workspaceFS=${pkgs.lib.boolToString workspaceFS}
    storeFS=${pkgs.lib.boolToString storeFS}
    runner=${guest.config.microvm.declaredRunner}/bin/microvm-run
    ${builtins.readFile ./launch.sh}
  '';
}
