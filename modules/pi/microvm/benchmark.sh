#!/usr/bin/env bash
# Run from a devShell with cargo, rustc and cc in Nix store bin directories.
set -euo pipefail
launcher=$(realpath "$1")
base=$(dirname "$(realpath "$0")")
project=$(mktemp -d)
trap 'rm -rf "$project"' EXIT
cd "$project"
mkdir src
printf '[package]\nname="round2"\nversion="0.1.0"\nedition="2021"\n' > Cargo.toml
for i in {1..300}; do
  echo "pub fn f$i() -> u32 { $i } // marker" > "src/m$i.rs"
  echo "pub mod m$i;" >> src/lib.rs
done
echo '#[test] fn check(){assert_eq!(m17::f17(),17);}' >> src/lib.rs
echo target > .gitignore
cp "$base/benchmark.ts" .
git init -q
git add .
git -c commit.gpgsign=false -c user.email=bench@example.invalid -c user.name=test commit -qm init
echo '// change' >> src/lib.rs

# Wait for the serial console before sending input. Leave stdin open during the test.
python3 - "$launcher" <<'PY'
import os, re, subprocess, sys
cmd = ["timeout", "180", sys.argv[1], "--dev-path", "."]
with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                      stderr=subprocess.STDOUT) as vm:
    output = bytearray()
    sent = False
    while chunk := os.read(vm.stdout.fileno(), 4096):
        output.extend(chunk)
        if not sent and b"exit shuts down the guest" in output:
            vm.stdin.write(b"""echo '{"type":"get_state"}' | pi --offline --no-session --no-mcp --no-extensions -e /workspace/benchmark.ts --mode rpc; exit\n""")
            vm.stdin.flush()
            sent = True
    if vm.wait() or b"BENCH done" not in output:
        sys.exit(output.decode(errors="replace")[-2400:])
    for line in re.sub(rb"\x1b\[[0-9;]*m", b"", output).splitlines():
        if line.startswith(b"BENCH "):
            print(line.decode())
PY
