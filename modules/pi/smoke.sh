#!/usr/bin/env bash
# Pass the built Home Manager activationPackage. Run outside a Nix build sandbox.
set -euo pipefail
generation=$(realpath "$1")
pi="$generation/home-path/bin/pi"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PI_CANARY=test
unset PI_CODING_AGENT_DIR TMUX_PANE
mkdir -p "$HOME/.pi/agent/extensions" "$tmp/project/.aws"
cp -L "$generation"/home-files/.pi/agent/extensions/*.ts "$HOME/.pi/agent/extensions/"
ln -s "$generation/home-files/.pi/agent/extensions/web.js" "$HOME/.pi/agent/extensions/"
ln -s "$generation/home-files/.agents" "$HOME/.agents"
cd "$tmp/project"
echo test > .env
echo test > .aws/config
echo '{"unrelated":true}' > "$HOME/.pi/agent/settings.json"
sed -n '/^_iNote .*"piSettings"$/,/^)/p' "$generation/activate" | tail -n +2 > "$tmp/settings.sh"
bash "$tmp/settings.sh"
bash "$tmp/settings.sh"
jq -e '.unrelated and .defaultTools == ["+codemode"]' "$HOME/.pi/agent/settings.json"
cat > "$HOME/.pi/agent/extensions/check.ts" <<'TS'
import guard from "./guard.ts";
export default function(pi) {
  pi.on("session_start", async () => {
    const tools = pi.getActiveTools();
    for (const name of ["codemode", "web_search", "fetch_content"])
      if (!tools.includes(name)) throw Error(name);
    let check;
    guard({on: (_, handler) => check = handler});
    for (const command of ["rm -rf work", "git push", "git reset --hard", "sudo true", "cat .env", "git status"]) {
      const result = await check({toolName:"bash", input:{command}}, {hasUI:false});
      if (!!result?.block !== (command !== "git status")) throw Error(command);
    }
    console.error("tools and guard OK");
  });
}
TS
[[ $("$pi" --version) == 1.12.0 ]]
{ echo '{"type":"bash","command":"test $HOME = /home/pi && test -z \"$PI_CANARY\" && test ! -s .env && test ! -e .aws/config && test -w . && echo isolated"}'; sleep 2; } |
  "$pi" --offline --no-session --mode rpc > "$tmp/out" 2> "$tmp/log"
cat "$tmp/log"
cat "$tmp/out"
grep -q 'tools and guard OK' "$tmp/log"
jq -es 'any(.[]; .command == "bash" and .data.exitCode == 0 and .data.output == "isolated\n")' "$tmp/out"
