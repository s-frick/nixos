import { existsSync, lstatSync, realpathSync } from "node:fs";
import { dirname, resolve, sep } from "node:path";
import { homedir } from "node:os";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const risky = /\bgit\b[^;&|\n]*\b(push|clean|reset\s+--hard)\b|\brm\s+[^;&|\n]*(?:-[a-z]*r[a-z]*|--recursive)\b|\bnixos-rebuild\b[^;&|\n]*\b(switch|boot|test)\b/i;
const secret = /(^|[\s/'"])(\.ssh|\.aws|\.gnupg|\.env(?:\.[\w.-]+)?|auth\.json|\.credentials\.json|id_rsa)(?=$|[\s/'"])/;

function inside(path: string, root: string) {
  return path === root || path.startsWith(root + sep);
}

export default function (pi: ExtensionAPI) {
  pi.on("tool_call", async (event, ctx) => {
    const deny = (reason: string) => ({ block: true, reason });
    if (event.toolName === "powershell") return deny("Only the sandboxed Bash shell is enabled.");
    if (event.toolName === "bash") {
      const command = String(event.input.command);
      if (/\bsudo\b/.test(command) || secret.test(command)) return deny("Protected command or credential");
      if (risky.test(command) && (!ctx.hasUI || !(await ctx.ui.confirm("Befehl erlauben?", command)))) {
        return deny("Confirmation required");
      }
    }
    if (!["read", "edit", "write", "grep", "find", "ls"].includes(event.toolName)) return;
    const root = realpathSync(ctx.cwd);
    const path = resolve(root, String(event.input.path ?? ".").replace(/^~\//, homedir() + "/"));
    if (secret.test(path)) return deny("Protected path");
    try {
      let parent = path;
      while (!existsSync(parent)) {
        if (lstatSync(parent, { throwIfNoEntry: false })?.isSymbolicLink()) return deny("Dangling link");
        parent = dirname(parent);
      }
      const target = realpathSync(parent);
      if (secret.test(target)) return deny("Protected path");
      if (event.toolName === "read" && inside(target, "/nix/store")) return;
      if (!inside(target, root)) return deny("Outside project directory");
    } catch {
      return deny("Cannot verify path");
    }
  });
}
