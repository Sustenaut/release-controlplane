// The pages, with storage answered here by stand-ins or pubtest's fake service, and the
// app's own calls to GitHub, replayed from each scenario's cassette (github-calls.js). A
// page whose subject is not what GitHub said reads a stand-in for the app's reader.
import { Given, Then, When } from "@cucumber/cucumber";
import assert from "node:assert/strict";
import { createPublicKey, createVerify } from "node:crypto";
import { readFile } from "node:fs/promises";
import { cached, readiness, stateHistory } from "../server.js";
import { appJwt, reader } from "../github.js";
import { boards } from "../storage.js";
import { lastRun } from "../runs.js";
import { callLog, caller as defaultCaller, instanceOf } from "../calls.js";
import { changes } from "../history.js";
import { configFrom } from "../config.js";
import { accessCheck } from "../access.js";
import { fakeAccess } from "./fake-access.js";
import { credentials, githubCaller, logical, privateKey, scriptRepositories, scriptToken, suiteRead } from "./github-calls.js";
import { calling, count, routed } from "./features/support.js";

const OWNER = { name: "example-org", installation: "11", tenant: "release-example-org" };
const roles = (o) => ({ board: true, protect: true, govern: false, ...o });
const BOARD = {
  summary: "2 repos: 1 A, 1 D.",
  problems: [],
  repos: [
    { repo: "example-org/good", kind: "package", released: "v1.0.0", pubrules: "0.23.2", overall: "A", project: "tools", visibility: "public",
      grades: { quality: { letter: "A", start: { text: "SonarQube Cloud: A" }, steps: [] }, security: { letter: "A" }, delivery: { letter: "A" } } },
    { repo: "example-org/bad", kind: "service", released: "-", pubrules: "<b>old</b>", overall: "D", project: "tools", visibility: "private",
      grades: { quality: { letter: "D", start: { letter: "A", text: "Start at A" }, steps: [{ text: "3 open <issues>", delta: -3 }] }, security: { letter: "A" }, delivery: { letter: "B" } } },
  ],
};
const STATE = { owner: "example-org", repos: { good: roles({ project: "tools", govern: true }), bad: roles({ protect: false }) } };
const SHA = "a".repeat(40);

// The site's readers, as the app's handler takes them.
Given("the site of {string}, whose board shows a good and a bad repository", function (owner) {
  assert.equal(owner, OWNER.name);
  this.site = {
    owner: OWNER,
    access: fakeAccess(),
    storage: { latest: async () => BOARD, log: async () => [{ hash: "a".repeat(64), time: "2026-10-30T10:00:00Z", principal: "github:x/y" }] },
    github: {
      state: async () => STATE,
      stateFile: async () => ({ state: STATE, sha: SHA }),
      repositories: async () => ["bad", "good", "unlisted"],
      commits: async () => [
        { sha: "new", message: "Govern good", author: "David", time: "2026-10-30T11:00:00Z" },
        { sha: "old", message: "Seed", author: "David", time: "2026-10-30T09:00:00Z" },
      ],
    },
  };
});

Given("the board isn't there yet", function () {
  this.site.storage.latest = async () => null;
});

Given("storage fails, saying {string}", function (said) {
  this.site.storage.latest = async () => { throw new Error(said); };
});

Given("the site reads its state from GitHub", function () {
  this.site.github = readerApp(this);
});

Given("the app isn't ready, saying {string}", function (problem) {
  this.site.ready = async () => problem;
});

Given("every read is recorded", function () {
  this.asked = [];
  for (const reads of [this.site.storage, this.site.github]) {
    for (const [name, read] of Object.entries(reads)) reads[name] = async (owner, ...rest) => (this.asked.push(owner), read(owner, ...rest));
  }
});

Then("every read asked for this deployment's owner", function () {
  assert.ok(this.asked.length >= 1, "nothing was read");
  assert.ok(this.asked.every((o) => o === OWNER), `a read asked for ${JSON.stringify(this.asked)}`);
});

Given("the board's workflow last ran at {string}, ending in {string}, its page {string}", function (time, conclusion, url) {
  this.site.boardRun = async () => ({ time, conclusion, url });
});

Given("the fleet runs page is {string}", function (url) {
  this.site.fleetRuns = url;
});

Given("the board's workflow can't be read, GitHub saying {string}", function (said) {
  this.site.boardRun = async () => { throw new Error(said); };
});

Given("the owner has a writer", function () {
  this.site.owner = { ...OWNER, writerInstallation: "3" };
  this.site.save = { save: async () => { throw new Error("no save"); } };
});

// Keycloak answered here: the hash, and userinfo as given; a token is only a token.
function keycloakAnswers(world, answers) {
  return accessCheck({
    realmUrl: "https://auth.test/r", clientId: "c", clientSecret: "s", role: "release", now: () => world.time,
    request: async (url) => {
      const { status, body } = world.keycloakDown ? { status: 0 } : answers(url);
      if (status === 0) throw new Error("connection refused");
      return { status, ok: status === 200, json: async () => body };
    },
  });
}

Given("Keycloak says my sign-in has ended", function () {
  this.site.access = keycloakAnswers(this, (url) => (url.endsWith("access-state") ? { status: 200, body: { hash: "h" } } : { status: 401, body: {} }));
});

Given("the site asks Keycloak, which grants {string}", function (granted) {
  this.site.access = keycloakAnswers(this, (url) => (url.endsWith("access-state") ? { status: 200, body: { hash: "h" } } : { status: 200, body: { access: granted.split(",") } }));
});

// Readiness, a read kept for a while, and the state history, each on stand-ins that fail
// until the failure ends, and count their calls.
Given("a readiness check that fails, saying {string}", function (problem) {
  this.failing = true;
  this.ready = readiness(async () => {
    count(this, "the readiness check");
    if (this.failing) throw new Error(problem);
  }, () => this.time);
});

Given("the failure ends", function () {
  this.failing = false;
});

Given("readiness was asked", async function () {
  await this.ready();
});

When("readiness is asked", async function () {
  await this.attempt(() => this.ready());
});

Given("a read, kept for a minute, that fails at first", function () {
  this.failing = true;
  // What it reads is how many reads there have been.
  this.read = cached(async () => {
    count(this, "the read");
    if (this.failing) throw new Error("no");
    return this.calls["the read"];
  }, () => this.time);
});

Given("the read was asked for {string}", async function (key) {
  await this.read(key).catch(() => null);
});

When("the read is asked for {string}", async function (key) {
  await this.attempt(() => this.read(key));
});

Given("a state history whose reads of a state fail at first", function () {
  this.failing = true;
  this.history = stateHistory({
    commits: async () => [{ sha: "c1", message: "m", author: "a", time: "t" }],
    state: async () => {
      count(this, "the state read");
      if (this.failing) throw new Error("no");
      return STATE;
    },
  });
});

Given("the state history was read", async function () {
  await this.history(OWNER).catch(() => null);
});

When("the state history is read", async function () {
  await this.attempt(() => this.history(OWNER));
});

Given("the state before:", function (doc) {
  this.before = JSON.parse(doc);
});

Given("the state after:", function (doc) {
  this.after = JSON.parse(doc);
});

When("the changes from one to the other are listed", async function () {
  await this.attempt(() => changes(this.before, this.after));
});

When("the app {string} makes its token at {int} seconds past the epoch", async function (app, seconds) {
  await this.attempt(() => appJwt(app, privateKey, seconds * 1000));
});

Then("the result is a JWT signed with the app's key, claiming:", function (doc) {
  const [head, body, signature] = String(this.pubtest.result).split(".");
  assert.deepEqual(JSON.parse(Buffer.from(body, "base64url")), JSON.parse(doc));
  assert.ok(createVerify("RSA-SHA256").update(`${head}.${body}`).verify(createPublicKey(privateKey), signature, "base64url"), "the signature doesn't check");
});

// The reader app, calling GitHub: the token of a scenario that says until when GitHub
// gives it one, or else the one GitHub mints.
function readerApp(world) {
  const { appId, appKey, installation, now } = credentials(world);
  world.owner = { ...OWNER, installation };
  return reader({ appId, appKey }, { caller: githubCaller(world), now });
}

Given("the time is {string}", function (time) {
  this.time = Date.parse(time);
});

Given("GitHub gives an installation's token until {string}", async function (time) {
  await scriptToken(this, time);
});

Given("GitHub lists {int} repositories to the installation, the last named {string}", function (count, last) {
  scriptRepositories(this, [...Array.from({ length: count - 1 }, (_, i) => `r${i}`), last]);
});

Given("the reader app", function () {
  this.reader = readerApp(this);
});

Given("the reader has read the state", async function () {
  await this.reader.state(this.owner);
});

Given("the reader has read the state file", async function () {
  this.stateRead = await this.reader.stateFile(this.owner);
});

When("the reader reads the state", async function () {
  await this.attempt(() => this.reader.state(this.owner));
});

// Its sha as the path GitHub has that blob at, on main.
When("the reader reads the state file, and whose blob its sha is", async function () {
  await this.attempt(async () => {
    const file = await this.reader.stateFile(this.owner);
    const { tree } = await suiteRead(this)(`/repos/${OWNER.name}/release-state/git/trees/main`);
    return { ...file, sha: tree.find((f) => f.sha === file.sha)?.path ?? file.sha };
  });
});

// A commit the scenario labelled is listed by its label.
When("the reader reads the commits", async function () {
  await this.attempt(async () => (await this.reader.commits(this.owner)).map((c) => ({ ...c, sha: logical(this, c.sha) })));
});

When("the reader lists the repositories", async function () {
  await this.attempt(() => this.reader.repositories(this.owner));
});

// What the app asked of GitHub, in order, each request with whose token it carried.
When("what was asked of GitHub is listed", async function () {
  await this.attempt(() => this.askedOfGitHub);
});

Given("the board store, asking the {string} service for storage, with the token {string}", function (name, token) {
  this.token = token;
  this.store = boards({ storageUrl: "https://storage.test", storageTokenFile: "f" }, { caller: calling(this, name, "https://storage.test"), readFile: async () => `${this.token}\n` });
});

Given("the storage token becomes {string}", function (token) {
  this.token = token;
});

Given("storage never answers in time", function () {
  this.fetching = async (url, init) => {
    count(this, "storage");
    (this.signals.storage ??= []).push(init.signal);
    throw new DOMException("The operation timed out.", "TimeoutError");
  };
});

Given("the board of {string} was read", async function (tenant) {
  await this.store.latest({ tenant });
});

When("the board of {string} is read", async function (tenant) {
  await this.attempt(() => this.store.latest({ tenant }));
});

When("the board's log of {string} is read", async function (tenant) {
  await this.attempt(() => this.store.log({ tenant }));
});

Given("the call log of the sender {string}, sending to the {string} service with the token file {string}", function (sender, name, file) {
  this.callSink = callLog({ storageUrl: "https://storage.test", storageTokenFile: file }, {
    sender, start: false, fetch: routed(this, name, "https://storage.test"), readFile: async (path) => `token from ${path}\n`,
  });
  this.store = boards({ storageUrl: "https://storage.test", storageTokenFile: "f" }, {
    caller: defaultCaller({ fetch: routed(this, name, "https://storage.test"), sink: this.callSink }), readFile: async () => "t",
  });
});

When("the board of {string} is read, and the call log sent", async function (tenant) {
  await this.attempt(async () => {
    await this.store.latest({ tenant });
    await this.callSink.flush();
  });
});

When("the call log is made for the sender {string}", async function (sender) {
  await this.attempt(() => callLog({ storageUrl: "https://storage.test", storageTokenFile: "/token" }, { sender, start: false }));
});

When("the call log is made for the sender {string}, with the environment:", async function (sender, table) {
  const env = Object.fromEntries(table.raw());
  await this.attempt(() => callLog({ storageUrl: "https://storage.test", storageTokenFile: "/token" }, { sender, start: false, env }));
});

When("the call log is made for the pod {string}, with the environment:", async function (pod, table) {
  const env = { HOSTNAME: pod, ...Object.fromEntries(table.raw()) };
  await this.attempt(() => callLog({ storageUrl: "https://storage.test", storageTokenFile: "/token" }, { sender: instanceOf(env), start: false, env }));
});

Then("its instance is {string}", function (instance) {
  assert.equal(this.pubtest.result.sender, instance);
});

Then("its heartbeat is of {string}, as {string}, every {int} seconds", function (project, sender, seconds) {
  const { projects, sender: as, everySeconds } = this.pubtest.result.metric;
  assert.deepEqual({ projects, as, everySeconds }, { projects: [project], as: sender, everySeconds: seconds });
});

Then("it has no heartbeat", function () {
  assert.equal(this.pubtest.result.metric, null);
});

Then("pubrules.json's default of {string} is null, and deploy.yml renders it", async function (name) {
  const read = (file) => readFile(new URL(`../../${file}`, import.meta.url), "utf8");
  const { version, names, defaults } = JSON.parse(await read("pubrules.json")).variables;
  assert.deepEqual({ version, declared: names.includes(name), value: defaults[name] }, { version: 2, declared: true, value: null });
  assert.ok((await read(".github/workflows/deploy.yml")).includes(`"${name}=$(var ${name})"`));
});

When("the app's caller is made", async function () {
  await this.attempt(() => defaultCaller());
});

// The app's settings, as its environment gives them.
Given("the settings:", function (table) {
  this.settings = Object.fromEntries(table.raw());
});

Given("the setting {string} is empty", function (name) {
  this.settings[name] = "";
});

Given("the setting {string} is {string}", function (name, value) {
  this.settings[name] = value;
});

Given("the setting {string} is not set", function (name) {
  delete this.settings[name];
});

When("the config is read", async function () {
  await this.attempt(() => configFrom(this.settings));
});

Given("the last run read from the workflow {string}", function (workflow) {
  this.lastRun = lastRun(workflow, { caller: githubCaller(this) });
});

Given("the last run read from the workflow {string} by a caller that doesn't know the operation", function (workflow) {
  this.lastRun = lastRun(workflow, { caller: { call: async () => { throw new RangeError("not registered"); } } });
});

When("the last run is read", async function () {
  await this.attempt(() => this.lastRun());
});

Then("the caller waited {string} seconds between its tries", function (waits) {
  assert.equal(this.naps.join(", "), waits);
});
