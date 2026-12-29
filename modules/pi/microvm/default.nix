{ pkgs, inputs, system, workspaceFS ? false, storeFS ? false }:
let
  pi = inputs.pi-nix.packages.${system}.default;
  web = import ../web.nix { inherit pkgs; };
  skills = (import ../skills.nix { inherit pkgs; }) // {
    ponytail = "${import ../../claude-ponytail/source.nix { inherit pkgs; }}/skills/ponytail";
  };
  skillDir = pkgs.linkFarm "pi-guest-skills" skills;
  proxy = mode: pkgs.writeShellScript "pi-codex-forward" ''
    exec ${pkgs.python3}/bin/python3 -I ${./codex.py} ${mode}
  '';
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
        boot.kernelModules = [ "virtio_console" ];
        services.udev.extraRules = ''
          SUBSYSTEM=="virtio-ports", ATTR{name}=="pi.agentflow", GROUP="users", MODE="0660", SYMLINK+="pi-agentflow"
        '';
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
            mkdir -p "$HOME/.pi/agent/extensions" "$HOME/.agents"
            ln -sfn ${skillDir} "$HOME/.agents/skills"
            ln -sfn ${./agentflow.ts} "$HOME/.pi/agent/extensions/agentflow.ts"
            if [[ -f "$args/pi.codex" || -f "$args/pi.network" ]]; then
              ln -sfn ${web}/node_modules/pi-web-access/dist/index.js "$HOME/.pi/agent/extensions/web.js"
            fi
            if [[ -f "$args/pi.path" ]]; then
              export PATH="$PATH:$(cat "$args/pi.path")"
            fi
            if [[ -f "$args/pi.codex" ]]; then
              echo '{"provider":"openai","openaiSearchProviders":["openai-codex"],"openaiUseProviderBaseUrl":true,"toolActivation":"eager","tools":{"fetchContent":{"enabled":false},"sourceCheck":{"enabled":false}}}' > "$HOME/.pi/agent/web-search.json"
              # Pi parses a JWT-shaped local placeholder before using its Codex transport.
              echo '{"providers":{"openai-codex":{"baseUrl":"http://10.0.2.100:8080/codex","apiKey":"guest.eyJodHRwczovL2FwaS5vcGVuYWkuY29tL2F1dGgiOnsiY2hhdGdwdF9hY2NvdW50X2lkIjoiZ3Vlc3QifX0=.placeholder"}}}' > "$HOME/.pi/agent/models.json"
              echo '{"transport":"sse","defaultProvider":"openai-codex","defaultModel":"gpt-6-sol"}' > "$HOME/.pi/agent/settings.json"
              export PI_OFFLINE=1
              if [[ -f "$args/pi.smoke" ]]; then
                set -eu
                for i in {1..30}; do
                  if ${pkgs.iproute2}/bin/ip route get 10.0.2.100 >/dev/null 2>&1; then break; fi
                  sleep 0.5
                done
                [[ -z "$(${pkgs.iproute2}/bin/ip route show default)" ]]
                [[ ! -e "$HOME/.pi/agent/auth.json" ]]
                target=http://10.0.2.100:8080
                code=$(${pkgs.curl}/bin/curl -sS -m 5 -o /dev/null -w '%{http_code}' -X POST "$target/other")
                [[ "$code" == 404 ]]
                for n in 1 2; do
                  pi --no-session --no-mcp -p hello > "result$n" &
                done
                wait
                grep -qx PI_PROXY_OK result1
                grep -qx PI_PROXY_OK result2
                echo PI_PROXY_OK
                for skill in ${pkgs.lib.concatStringsSep " " (builtins.attrNames skills)}; do
                  test -r "$HOME/.agents/skills/$skill/SKILL.md"
                done
                echo PI_SKILLS_OK
                timeout 35 pi --no-session --no-mcp -p PI_TEST_SEARCH | tee search
                grep -qx PI_SEARCH_OK search
                echo pi-ok > output
                exit
              fi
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
    fixtureHook=${pkgs.writeShellScript "pi-agentflow-test" ''
      echo "$1" >> "$PI_FLOW_LOG"
    ''}
    monitor=${pkgs.writeShellScript "pi-agentflow-monitor" ''
      exec ${pkgs.python3}/bin/python3 -I ${./monitor.py} "$@"
    ''}
    codexProxy=${proxy "${pi}/bin/pi"}
    fixtureProxy=${proxy "--fixture"}
    virtiofsd=${pkgs.virtiofsd}/bin/virtiofsd
    workspaceFS=${pkgs.lib.boolToString workspaceFS}
    storeFS=${pkgs.lib.boolToString storeFS}
    runner=${guest.config.microvm.declaredRunner}/bin/microvm-run
    ${builtins.readFile ./launch.sh}
  '';
}
