opts=()
smoke=false
network=false
codex=false
while (($#)); do
  case "$1" in
    --codex) codex=true ;;
    --network) network=true ;;
    --smoke) smoke=true ;;
    --dev-path)
      paths=()
      IFS=: read -ra entries <<< "$PATH"
      for item in "${entries[@]}"; do
        dir=$(realpath -e "$item") || continue
        if [[ "$dir" =~ ^/nix/store/[a-z0-9]{32}-[a-zA-Z0-9+_.-]+/bin$ ]]; then
          paths+=("$dir")
        fi
      done
      if ((${#paths[@]})); then
        devpath=$(IFS=:; echo "${paths[*]}")
        opts+=(-fw_cfg "name=opt/io.systemd.credentials/pi.path,string=$devpath")
      fi
      ;;
    --help) echo "pi-microvm [--network | --codex] [--dev-path] PROJECT | --smoke"; exit ;;
    -*) echo "Unknown flag: $1" >&2; exit 2 ;;
    *) break ;;
  esac
  shift
done
[[ -r /dev/kvm && -w /dev/kvm ]] || { echo "KVM required" >&2; exit 1; }
if "$codex"; then
  if "$network"; then echo "--codex and --network are exclusive" >&2; exit 2; fi
  if "$smoke"; then codexProxy=$fixtureProxy; fi
  opts+=(-netdev "user,id=codex,restrict=on,ipv6=off,guestfwd=tcp:10.0.2.100:8080-cmd:$codexProxy"
         -device "virtio-net-pci,netdev=codex"
         -fw_cfg "name=opt/io.systemd.credentials/pi.codex,string=1")
fi

start_share() {
  local socket=$1 source=$2 pid
  shift 2
  "$virtiofsd" --socket-path="$socket" --shared-dir="$source" \
    --inode-file-handles=never --rlimit-nofile=0 "$@" &
  pid=$!
  daemons+=("$pid")
  for ((i=0; i<200; i++)); do
    [[ -S "$socket" ]] && return
    kill -0 "$pid" || return 1
    sleep 0.025
  done
  echo "Timed out waiting for $socket" >&2
  return 1
}

run_guest() (
  if "$smoke"; then set -- timeout 90 "$runner" "$@"; else set -- "$runner" "$@"; fi
  project=$PWD
  sockets=$(mktemp -d /tmp/pi-vfs.XXXXXXXX)
  daemons=()
  # shellcheck disable=SC2329 # called by EXIT trap
  cleanup() {
    for pid in "${daemons[@]}"; do kill "$pid" 2>/dev/null || true; done
    wait || true
    if [[ -n "${flowHook:-}" ]]; then
      AGENT_APP="Pi VM" "$flowHook" end </dev/null || true
    fi
    rm -rf "$sockets"
  }
  trap cleanup EXIT
  flowHook=""
  if "$smoke" && "$codex"; then
    flowHook=$fixtureHook
    export PI_FLOW_LOG="$sockets/log"
  elif [[ -n "${TMUX_PANE:-}" && -x "$HOME/.local/scripts/agent-hook" ]]; then
    flowHook="$HOME/.local/scripts/agent-hook"
  fi
  if [[ -n "$flowHook" ]]; then
    mkfifo "$sockets/flow.in" "$sockets/flow.out"
    "$monitor" "$flowHook" < "$sockets/flow.out" &
    daemons+=("$!")
    set -- "$@" -chardev "pipe,id=flow,path=$sockets/flow" -device virtio-serial-pci \
      -device "virtserialport,chardev=flow,name=pi.agentflow"
  fi
  if "$workspaceFS"; then
    cd "$sockets"
    start_share workspace.sock "$project" --cache=auto
  fi
  if "$storeFS"; then
    start_share store.sock /nix/store --readonly --cache=always
  fi
  "$@"
  if "$smoke" && "$codex"; then
    grep -qx prompt "$sockets/log"
    grep -qx stop "$sockets/log"
    echo PI_AGENTFLOW_OK
  fi
)

if "$smoke"; then
  [[ $# == 0 && "$network" == false ]] || exit 2
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  cd "$work"
  echo pi-test > input
  export PI_HOST_CANARY=forbidden
  run_guest "${opts[@]}" -fw_cfg name=opt/io.systemd.credentials/pi.smoke,string=1
  grep -qx pi-ok output
  exit
fi
[[ $# == 1 && -d "$1" ]] || { echo "Specify a project directory" >&2; exit 2; }
cd -P -- "$1"
case "$PWD" in /|/home|"$HOME"|/tmp|/nix|/nix/store) echo "Refusing broad share" >&2; exit 2 ;; esac
if "$network"; then
  echo "WARNING: unrestricted user networking, including LAN and host services." >&2
  opts+=(-fw_cfg "name=opt/io.systemd.credentials/pi.network,string=1" -netdev "user,id=net0" -device "virtio-net-pci,netdev=net0")
fi
echo "Sharing $PWD read-write in the guest."
run_guest "${opts[@]}"
