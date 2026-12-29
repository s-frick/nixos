import { closeSync, constants, openSync, writeSync } from "node:fs";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function agentflow(pi: ExtensionAPI) {
  function send(event: string) {
    try {
      const fd = openSync("/dev/pi-agentflow", constants.O_WRONLY | constants.O_NONBLOCK);
      try {
        writeSync(fd, process.pid + " " + event + "\n");
      } finally {
        closeSync(fd);
      }
    } catch { /* The host status channel is optional. */ }
  }
  pi.on("agent_start", () => send("prompt"));
  pi.on("agent_settled", () => send("stop"));
  pi.on("session_shutdown", () => send("end"));
}
