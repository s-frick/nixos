import { execFileSync } from "node:child_process";
import { homedir } from "node:os";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
  function hook(event: string) {
    if (!process.env.TMUX_PANE) return;
    try {
      execFileSync(homedir() + "/.local/scripts/agent-hook", [event], {
        input: "{}", timeout: 2000, env: { ...process.env, AGENT_APP: "Pi" },
      });
    } catch { /* A closed pane must not interrupt the agent. */ }
  }
  pi.on("agent_start", () => hook("prompt"));
  pi.on("agent_settled", () => hook("stop"));
  pi.on("session_shutdown", () => hook("end"));
}
