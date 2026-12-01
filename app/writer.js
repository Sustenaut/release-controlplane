// Saving a state file as a pull request that merges itself, as the state writer app,
// which may write only to the state repositories. Its key is only on the server.
// Its requests are calls of the app's Caller (calls.js): the token is
// github.app-token's mint-in-app, the pull request github.edit-pr's open-pr.

import { randomBytes } from "node:crypto";
import { propose } from "pubpr";
import { caller as defaultCaller } from "./calls.js";
import { installationTokens } from "./github.js";

const STATE_FILE = "state.json";

export function stateText(state) {
  return `${JSON.stringify(state, null, 2)}\n`;
}

// A branch of its own for each save: when it is, and a part no other save has.
export function stateBranch(now, random = randomBytes) {
  const stamp = new Date(now).toISOString().replace(/\D/g, "").slice(0, 14);
  return `state/${stamp}-${random(3).toString("hex")}`;
}

export function writer({ writerId, writerKey }, { caller = defaultCaller(), now = Date.now, random = randomBytes } = {}) {
  const tokenFor = installationTokens({
    appId: writerId, appKey: writerKey, caller, now, installationOf: (owner) => owner.writerInstallation,
    permissions: { contents: "write", pull_requests: "write" },
  });
  const fetch = caller.fetch("github.edit-pr", "open-pr");
  return {
    save(owner, { state, sha, note, who }) {
      return propose({
        repo: `${owner.name}/release-state`,
        base: "main",
        branch: stateBranch(now(), random),
        title: note,
        body: `Requested by ${who} in the release control plane.`,
        message: `${note}\n\nRequested-by: ${who}\n`,
        changes: { [STATE_FILE]: stateText(state) },
        expect: { [STATE_FILE]: sha },
        autoMerge: true,
        token: () => tokenFor(owner),
        fetch,
      });
    },
  };
}
