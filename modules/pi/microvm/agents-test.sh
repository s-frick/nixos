#!/usr/bin/env bash
# Host and guest must use Git >= 2.48 for relative worktree metadata.
set -euo pipefail
launcher=$(realpath "$1")
project=$(mktemp -d)
trap 'rm -rf "$project"' EXIT
cd "$project"
git init -q
echo original > sample
git add sample
git -c commit.gpgsign=false -c user.email=bench@example.invalid -c user.name=test commit -qm initial
cat > check.sh <<'GUEST'
set -eu
! pi-agent start ../bad
pi-agent start one
pi-agent start two
sleep 3
pi-agent list
pi-agent start one
for name in one two; do
  dir=/workspace/.pi-worktrees/$name
  cache=/workspace/.pi-worktrees/.cache/$name
  tmux -L pi list-panes -t "pi-$name" -F '#{pane_current_command} #{pane_current_path}'
  [[ $(tmux -L pi display-message -pt "pi-$name" '#{pane_current_command}') == pi ]]
  tmux -L pi capture-pane -pt "pi-$name" | head -6
  [[ $(tmux -L pi display-message -pt "pi-$name" '#{pane_current_path}') == "$dir" ]]
  (sleep 1; printf '\007d') | timeout 10 script -qec "pi-agent attach $name" /dev/null > /dev/null
  tmux -L pi has-session -t "=pi-$name"
  [[ $(tmux -L pi show-environment -t "pi-$name" XDG_CACHE_HOME) == "XDG_CACHE_HOME=$cache" ]]
  if [[ -f second ]]; then
    grep -qx "$name" "$dir/sample"
    grep -qx "$name" "$cache/marker"
  else
    echo "$name" > "$dir/sample"
    echo "$name" > "$cache/marker"
  fi
done
tmux -L pi kill-server
echo TEAM_OK
GUEST
for round in first second; do
  python3 - "$launcher" <<'PY'
import os, subprocess, sys
with subprocess.Popen(["timeout", "100", sys.argv[1], "."], stdin=subprocess.PIPE,
                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as vm:
    output = bytearray()
    sent = False
    while chunk := os.read(vm.stdout.fileno(), 4096):
        output.extend(chunk)
        if not sent and b"exit shuts down the guest" in output:
            vm.stdin.write(b"bash check.sh; exit\n")
            vm.stdin.flush()
            sent = True
    print(output.decode(errors="replace")[-1700:])
    if vm.wait() or b"TEAM_OK" not in output:
        sys.exit(1)
PY
  for name in one two; do
    tree=.pi-worktrees/$name
    [[ $(git -C "$tree" branch --show-current) == "pi/$name" ]]
    grep -qx "$name" "$tree/sample"
  done
  grep -qx original sample
  touch second
done
