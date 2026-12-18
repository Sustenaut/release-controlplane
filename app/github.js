// Reading the state repositories as the reader app, through pubpr's request
// function. Each owner has its own installation, so each gets its own token, which
// asks for Contents read and nothing else, kept until shortly before it expires.
// Each request is a call of the app's Caller (calls.js): a read is
// github.board-read's read, a token github.app-token's mint-in-app.

import { createSign } from "node:crypto";
import { github } from "pubpr";
import { caller as defaultCaller } from "./calls.js";

const STATE_FILE = "state.json";
const b64url = (value) => Buffer.from(value).toString("base64url");

export function appJwt(appId, key, now = Date.now()) {
  const seconds = Math.floor(now / 1000);
  // GitHub allows ten minutes, and a clock a little behind its own.
  const claims = { iat: seconds - 60, exp: seconds + 540, iss: appId };
  const body = `${b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }))}.${b64url(JSON.stringify(claims))}`;
  return `${body}.${createSign("RSA-SHA256").update(body).sign(key, "base64url")}`;
}

// A function from an owner to a token for its installation, each kept until shortly
// before it expires, each minted as the Caller's github.app-token mint-in-app.
export function installationTokens({ appId, appKey, installationOf, permissions, caller, now = Date.now }) {
  const tokens = new Map();
  const fetch = caller.fetch("github.app-token", "mint-in-app");
  return async (owner) => {
    const held = tokens.get(owner.name);
    if (held && held.expires - now() > 60_000) return held.token;
    const api = github({ token: appJwt(appId, appKey, now()), fetch });
    const made = await api(`/app/installations/${installationOf(owner)}/access_tokens`, {
      method: "POST",
      body: { permissions },
    });
    tokens.set(owner.name, { token: made.token, expires: Date.parse(made.expires_at) });
    return made.token;
  };
}

// The nightly app, which opens pubrules' nightly pull requests and its security phase's
// (titled "Security: ..."). Its pull requests are named for which they are; any other
// app's, a scheduled process too, for the app.
export const NIGHTLY_APP = "sustenaut-nightly";
const SEARCH_PAGES = 10;

// What the board calls a pull request an app opened: nightly, security, or the app's name.
export function pullKind(login, title) {
  const app = String(login).replace(/\[bot\]$/, "");
  if (app !== NIGHTLY_APP) return app;
  return /^security\b/i.test(String(title)) ? "security" : "nightly";
}

export function reader({ appId, appKey }, { caller = defaultCaller(), now = Date.now } = {}) {
  const tokenFor = installationTokens({
    appId, appKey, caller, now, installationOf: (owner) => owner.installation, permissions: { contents: "read" },
  });
  // The pull requests are read with a token of their own, for Pull requests read
  // and nothing else, so the state's token stays Contents read only.
  const pullsTokenFor = installationTokens({
    appId, appKey, caller, now, installationOf: (owner) => owner.installation, permissions: { pull_requests: "read" },
  });
  const fetch = caller.fetch("github.board-read", "read");
  const forOwner = (owner) => github({ token: () => tokenFor(owner), fetch });
  const at = (owner) => `/repos/${owner.name}/release-state`;

  return {
    // The open pull requests apps opened on the owner's repositories (the nightly app's,
    // and any other scheduled process's), in one search, a page of a hundred at a time:
    // people's pull requests are left out. Each is its repository, as owner/name, its
    // number, title and page, and its kind (pullKind).
    async scheduledPulls(owner) {
      const read = github({ token: () => pullsTokenFor(owner), fetch });
      const q = encodeURIComponent(`is:pr is:open org:${owner.name}`);
      const pulls = [];
      for (let page = 1; page <= SEARCH_PAGES; page++) {
        const found = await read(`/search/issues?q=${q}&per_page=100${page > 1 ? `&page=${page}` : ""}`);
        for (const item of found.items) {
          if (item.user?.type !== "Bot") continue;
          pulls.push({
            repo: item.repository_url.split("/repos/").pop(),
            number: item.number,
            title: item.title,
            url: item.html_url,
            kind: pullKind(item.user.login, item.title),
          });
        }
        if (found.items.length < 100) break;
      }
      return pulls;
    },
    // The state file as it is on main, or at a commit, parsed.
    async state(owner, ref = "main") {
      const text = await forOwner(owner)(`${at(owner)}/contents/${STATE_FILE}?ref=${ref}`, { raw: true });
      return JSON.parse(text);
    },
    // The state file on main, with its blob sha, which a save says it was read at.
    async stateFile(owner) {
      const found = await forOwner(owner)(`${at(owner)}/contents/${STATE_FILE}?ref=main`);
      return { state: JSON.parse(Buffer.from(found.content, "base64").toString("utf8")), sha: found.sha };
    },
    // The names of the owner's repositories this app can see.
    async repositories(owner) {
      const names = [];
      for (let page = 1; page <= 10; page++) {
        const found = await forOwner(owner)(`/installation/repositories?per_page=100&page=${page}`);
        names.push(...found.repositories.map((r) => r.name));
        if (found.repositories.length < 100) break;
      }
      return names.sort((a, b) => a.localeCompare(b));
    },
    // The commits that changed the state file, newest first.
    async commits(owner, count = 20) {
      const found = await forOwner(owner)(`${at(owner)}/commits?path=${STATE_FILE}&per_page=${count}`);
      return found.map((c) => ({
        sha: c.sha,
        message: c.commit.message.split("\n")[0],
        author: c.commit.author?.name ?? "",
        time: c.commit.author?.date ?? "",
      }));
    },
  };
}
