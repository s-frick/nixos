import { createBashTool, createReadTool, createWriteTool, createEditTool } from "@earendil-works/pi-coding-agent";
import assert from "node:assert/strict";

export default function benchmark(pi) {
  pi.on("session_start", async () => {
    const cwd = "/workspace";
    const bash = createBashTool(cwd);
    const read = createReadTool(cwd);
    const write = createWriteTool(cwd);
    const edit = createEditTool(cwd);
    async function run(command: string) {
      const result = await bash.execute("bash", { command });
      return result.content[0].text.trim();
    }
    async function measure(name: string, count: number, fn: () => Promise<unknown>) {
      const times: number[] = [];
      for (let i = 0; i < count; i++) {
        const start = performance.now();
        await fn();
        times.push(performance.now() - start);
      }
      times.sort((a, b) => a - b);
      const median = (times[Math.floor((count - 1) / 2)] + times[Math.floor(count / 2)]) / 2;
      console.error("BENCH " + name + " median_ms=" + median.toFixed(2) +
        " p95_ms=" + times[Math.ceil(count * .95) - 1].toFixed(2));
    }

    for (const phase of ["first", "repeat"]) {
      console.error("BENCH " + phase);
      await measure("bash", 100, async () => assert.equal(await run("printf ok"), "ok"));
      await measure("search", 10, async () => assert.equal(await run("grep -r marker src | wc -l"), "300"));
      await measure("files", 20, async () => {
        const path = "case.txt";
        await write.execute("write", { path, content: "before" });
        await edit.execute("edit", { path, edits: [{oldText: "before", newText: "after"}] });
        assert.equal((await read.execute("read", {path})).content[0].text.trim(), "after");
      });
      await measure("git", 5, async () => assert.match(await run("git status --short && git diff --stat"), /src\/lib.rs/));
      await measure("cargo", 1, async () => assert.match(await run("cargo test --offline --quiet"), /1 passed; 0 failed/));
    }
    console.error("BENCH done");
  });
}
