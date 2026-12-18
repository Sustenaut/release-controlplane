// The board's Version column and its grades' hovers, on the site the app's scenarios
// make (app.steps.js): its board is a stand-in's, and the open pull requests of scheduled processes
// a stand-in's too, or the reader app's, calling GitHub through the scenario's harness.
import { Given, Then, When } from "@cucumber/cucumber";
import assert from "node:assert/strict";
import { reader } from "../github.js";
import { count } from "./features/support.js";
import { credentials, githubCaller } from "./github-calls.js";

const OWNER = { name: "example-org", installation: "11", tenant: "release-example-org" };

// The board the site shows, to change before the first page is asked for.
async function board(world) {
  world.board ??= structuredClone(await world.site.storage.latest());
  world.site.storage.latest = async () => world.board;
  return world.board;
}

async function row(world, repo) {
  const found = (await board(world)).repos.find((r) => r.repo === repo);
  assert.ok(found, `the board has no ${repo}`);
  return found;
}

// A pull request a scheduled process has open, as the search names it: nightly,
// security, or the app's name.
function opens(world, kind, number, repo, title) {
  (world.pulls ??= []).push({ repo, number, title, url: `https://github.com/${repo}/pull/${number}`, kind });
  world.site.github.scheduledPulls = async () => {
    count(world, "the pull request search");
    return world.pulls;
  };
}

Given("the nightly app has pull request {int} open on {string}, titled {string}", function (number, repo, title) {
  opens(this, /^security\b/i.test(title) ? "security" : "nightly", number, repo, title);
});

Given("the {string} app has pull request {int} open on {string}, titled {string}", function (app, number, repo, title) {
  opens(this, app, number, repo, title);
});

Given("no scheduled process has a pull request open", function () {
  this.site.github.scheduledPulls = async () => {
    count(this, "the pull request search");
    return [];
  };
});

Given("the pull requests can't be read, GitHub saying {string}", function (said) {
  this.site.github.scheduledPulls = async () => {
    count(this, "the pull request search");
    throw new Error(said);
  };
});

// The reader app's search, its token the one GitHub gives as the scenario says.
Given("the site reads the pull requests from GitHub", function () {
  const { appId, appKey, now } = credentials(this);
  this.site.github.scheduledPulls = reader({ appId, appKey }, { caller: githubCaller(this), now }).scheduledPulls;
});

Given("the pull request reader", function () {
  const { appId, appKey, installation, now } = credentials(this);
  this.owner = { ...OWNER, installation };
  this.reader = reader({ appId, appKey }, { caller: githubCaller(this), now });
});

When("the reader reads the pull requests", async function () {
  await this.attempt(() => this.reader.scheduledPulls(this.owner));
});

Given("the board's latest pubrules is {string}", async function (version) {
  (await board(this)).pubrules = version;
});

Given("{string} pins pubrules {string}", async function (repo, pinned) {
  (await row(this, repo)).pubrules = pinned;
});

Given("{string}'s {word} grade is:", async function (repo, key, doc) {
  (await row(this, repo)).grades[key] = JSON.parse(doc);
});

// A cell's text, its tags taken out and its characters as a browser shows them.
const text = (html) => html.replace(/<[^>]*>/g, "").replace(/&#(\d+);/g, (_, c) => String.fromCharCode(Number(c))).trim();

// The board's row of a repository: from its first cell to the next row's.
function rowHtml(world, repo) {
  const page = world.pubtest.answer?.text ?? "";
  const rows = page.split('<tr><td class="mono">').slice(1);
  const found = rows.find((r) => r.startsWith(`${repo} `) || r.startsWith(`${repo}<`));
  assert.ok(found, `the board shows no row for ${repo}`);
  return found;
}

Then("{string}'s version is {string}", function (repo, version) {
  const cells = rowHtml(this, repo).split("</td>");
  assert.equal(text(cells[2]), version);
});

// A link of the version cell: the one to the page, its text up to its icon the label.
function link(world, repo, url) {
  const cell = rowHtml(world, repo).split("</td>")[2];
  const found = cell.match(new RegExp(`<a href="${url.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}"[^>]*>(.*?)</a>`));
  assert.ok(found, `the version is ${cell}`);
  return found;
}

Then("{string}'s version links {string} to {string}", function (repo, label, url) {
  assert.equal(text(link(this, repo, url)[1].split('<span class="ext"')[0]), label);
});

Then("{string}'s link to {string} opens in a new tab, with an external-link icon", function (repo, url) {
  const [a] = link(this, repo, url);
  assert.ok(a.includes(' target="_blank"') && a.includes(' rel="noopener noreferrer"'), a);
  assert.ok(a.includes('<span class="ext" aria-hidden="true">↗</span>'), a);
  assert.ok(a.includes("(opens in a new tab)"), a);
});

Then("{string}'s version links, in order, are {string}", function (repo, labels) {
  const cell = rowHtml(this, repo).split("</td>")[2];
  const found = [...cell.matchAll(/<a [^>]*>(.*?)<span class="ext"/g)].map((m) => text(m[1]));
  assert.equal(found.join(", "), labels);
});

// A grade's hover, as the lines of its table: each line's text and score.
Then("{string}'s {word} hover is:", function (repo, label, table) {
  const html = rowHtml(this, repo);
  const at = html.indexOf(`aria-label="${label} `);
  assert.ok(at >= 0, `${repo} has no ${label} grade`);
  const pop = html.slice(at).match(/<span class="pop" role="tooltip"><table><tbody>(.*?)<\/tbody><\/table>/s);
  assert.ok(pop, `${repo}'s ${label} grade has no hover`);
  const lines = [...pop[1].matchAll(/<tr[^>]*><td>(.*?)<\/td><td class="n">(.*?)<\/td><\/tr>/gs)].map((m) => [text(m[1]), text(m[2])]);
  assert.deepEqual(lines, table.raw());
});

Then("the board has the columns {string}", function (columns) {
  const heads = [...(this.pubtest.answer?.text ?? "").matchAll(/<th>(.*?)<\/th>/g)].map((m) => m[1]);
  assert.equal(heads.slice(0, columns.split(", ").length).join(", "), columns);
});
