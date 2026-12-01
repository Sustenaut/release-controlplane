// The steps of gh.feature: gh as the code under test would run it, found on PATH, where
// pubtest's shim is while its scenario is recorded or replayed. Its standard input is
// empty: a shim reads a pipe to its end, and one left open has none.
import { When } from "@cucumber/cucumber";
import { spawnSync } from "node:child_process";
import { repositories } from "@sustenaut/integrations/testing/github.js";

When("gh reads {string} of {string}", async function (path, name) {
  await this.attempt(() => {
    const { recorded } = repositories(this.pubtest)[name];
    const { status, stdout, stderr, error } = spawnSync("gh", ["api", "-X", "GET", `repos/${recorded}/contents/${path}`], { stdio: ["ignore", "pipe", "pipe"], encoding: "utf8" });
    if (status !== 0) throw error ?? new Error(`gh exited ${status}: ${stderr}`);
    const read = JSON.parse(stdout);
    return { ...read, text: Buffer.from(read.content, "base64").toString("utf8") };
  });
});
