// The app's calls to GitHub in these scenarios: its Caller on pubtest's record/replay
// harness. Replaying (the default), each scenario is answered from its cassette in
// ../release-controlplane-data; recording (`pubtest record`), from a private repository
// integrations' steps make in the GitHub test org for it. The code under test and the
// scenario name the repository as the scenario does (example-org/release-state), and only
// here, on the way out, is a recording's real one put in its place.
//
// What was asked of GitHub is kept as the code asked it, for a scenario to list.
import { createPublicKey, createVerify, generateKeyPairSync } from "node:crypto";
import { Caller, MemorySink } from "@sustenaut/integrations/caller.js";
import { APP_KEY, CLIENT_ID, INSTALLATION_ID, REPLAY_TOKEN, repositories, token as recorderToken } from "@sustenaut/integrations/testing/github.js";
import { currentTransport, MODE, NAMES, namesFrom } from "@sustenaut/integrations/transports.js";
import { callerOptions } from "@sustenaut/pubtest/cassettes";
import { REPO } from "../calls.js";
import { github } from "pubpr";

const API = "https://api.github.com";
const MINT = /^\/app\/installations\/\d+\/access_tokens$/;

export const { privateKey } = generateKeyPairSync("rsa", {
  modulusLength: 2048, privateKeyEncoding: { type: "pkcs8", format: "pem" }, publicKeyEncoding: { type: "spki", format: "pem" },
});

const recording = () => process.env[MODE] === "record";

// The scenario's harness. Without it a call would reach the network, so it refuses.
function tape(world) {
  if (!world.pubtest.tape) throw new Error('the GitHub scenarios replay cassettes: pubrules.json sets "pubtest": {"cassettes": true} and @sustenaut/integrations is installed');
  return world.pubtest.tape;
}

// A text with each of the scenario's repositories as a recording has it.
function actual(world, text) {
  for (const [name, { recorded }] of Object.entries(repositories(world.pubtest))) text = text.split(`/repos/${name}/`).join(`/repos/${recorded}/`);
  return text;
}

// A text as the scenario says it: each repository by its name, each labelled commit by
// its label, and a recording's installation as the stand-in's.
export function logical(world, text) {
  for (const [name, { recorded, commits }] of Object.entries(repositories(world.pubtest))) {
    text = text.split(`/${recorded}/`).join(`/${name}/`);
    for (const [label, sha] of Object.entries(commits)) text = text.split(sha).join(label);
  }
  return world.installation ? text.split(`/app/installations/${world.installation}/`).join("/app/installations/11/") : text;
}

// Whose the Authorization of a request is.
function whose(world, authorization) {
  if (authorization === null) return "nobody";
  const given = authorization.replace(/^Bearer /, "");
  if (world.tokens.has(given)) return "the installation";
  const [head, body, signature] = given.split(".");
  if (signature && createVerify("RSA-SHA256").update(`${head}.${body}`).verify(createPublicKey(world.appKey), signature, "base64url")) return "the app";
  return "someone else";
}

// A fetch on the scenario's transport, which keeps what each request asked.
function keeping(world) {
  return async (url, init = {}) => {
    const path = String(url).slice(API.length);
    (world.signals.github ??= []).push(init.signal);
    const minting = MINT.test(path);
    const entry = { request: `${init.method ?? "GET"} ${logical(world, path)}`, by: whose(world, new Headers(init.headers ?? {}).get("authorization")) };
    if (minting) entry.sent = JSON.parse(typeof init.body === "string" ? init.body : new TextDecoder().decode(init.body));
    world.askedOfGitHub.push(entry);
    const response = await currentTransport().fetch(actual(world, String(url)), init);
    if (minting && response.ok) world.tokens.add((await response.clone().json()).token);
    return response;
  };
}

// The app's Caller, calling GitHub on the scenario's transport and clock, with no jitter;
// its records and its waits are kept.
export function githubCaller(world) {
  if (!world.githubCaller) {
    const { clock, sleep } = callerOptions({ tape: tape(world) });
    world.sink = new MemorySink();
    world.naps = [];
    world.askedOfGitHub = [];
    world.tokens = new Set();
    world.githubCaller = new Caller(REPO, "web", {
      fetch: keeping(world), sink: world.sink, clock, random: () => 1,
      sleep: async (s) => {
        world.naps.push(s);
        await sleep(s);
      },
    });
  }
  return world.githubCaller;
}

// GitHub answers each request for an installation's token with one that ends when told,
// as a fault. The token is the recorder app's while recording, so what is read with it is
// recorded; a fault's answer never is.
export async function scriptToken(world, until) {
  const token = Object.keys(repositories(world.pubtest)).length ? await recorderToken(world.pubtest) : REPLAY_TOKEN;
  tape(world).fault("github.app-token", "status 201", { where: "POST /app/installations/*/access_tokens", body: JSON.stringify({ token, expires_at: until }) });
  world.scripted = true;
}

// GitHub lists this many repositories to the installation, 100 a page, as faults: an
// installation with more than 100 of them is not made for a recording, and a listing of
// the test org's would name whatever else is in it.
export function scriptRepositories(world, names) {
  for (let page = 1; page <= Math.ceil(names.length / 100); page++) {
    const body = { total_count: names.length, repositories: names.slice((page - 1) * 100, page * 100).map((name) => ({ name })) };
    tape(world).fault("github.board-read", "status 200", { where: "GET /installation/repositories", nth: String(page), body: JSON.stringify(body) });
  }
}

// The app's id, key and installation, and its time. Where GitHub itself mints the token
// while recording, they are the recorder app's, which ./with-secrets exports, and the time
// is now: the key signs a JWT that is never recorded, and the token GitHub answers with is
// written as a placeholder. Everywhere else they are stand-ins.
export function credentials(world) {
  const real = recording() && !world.scripted;
  const missing = real ? [CLIENT_ID, APP_KEY, INSTALLATION_ID].filter((name) => !process.env[name]) : [];
  if (missing.length) throw new Error(`recording a token GitHub mints takes the recorder app's credentials, and ${missing.join(", ")} not set: run it through ./with-secrets`);
  const [appId, appKey, installation] = real ? [CLIENT_ID, APP_KEY, INSTALLATION_ID].map((name) => process.env[name]) : ["1", privateKey, "11"];
  if (real) {
    // Written as 11, like the repository's name as the scenario's; the customer's cleanup
    // puts the variable back, and it starts with the scenario's repository.
    if (!Object.keys(repositories(world.pubtest)).length) throw new Error("a step says what a GitHub repository holds before the app that reads it");
    process.env[NAMES] = JSON.stringify({ ...namesFrom(), [installation]: "11" });
  }
  Object.assign(world, { appKey, installation });
  return { appId, appKey, installation, now: real ? () => Date.now() : () => world.time };
}

// The suite's own reads of GitHub: recorded and replayed as the app's are, but not among
// what the app asked.
export function suiteRead(world) {
  const caller = githubCaller(world);
  const suite = new Caller(REPO, "web", { ...callerOptions({ tape: tape(world) }), fetch: (url, init) => currentTransport().fetch(actual(world, String(url)), init), sink: caller.sink });
  return github({ token: () => recorderToken(world.pubtest), fetch: suite.fetch("github.board-read", "read") });
}
