"""Steps for the hourly security check: bin/floors-merge and bin/wait-for-wave run against
stand-ins for gh and curl, as is bin/floors-pull, and the workflows read as YAML."""

from __future__ import annotations

import hashlib
import json
from pathlib import Path

import pytest
import yaml
from pubtest.steps.programs import run_command
from pubtest.steps.standins import standins
from pytest_bdd import given, parsers, scenarios, then, when

scenarios("security_floors.feature")

ROOT = Path(__file__).resolve().parents[2]
REPO = "Sustenaut/release-state"
RUN = f"api repos/{REPO}/actions/runs"


@pytest.fixture
def pull():
    return {"now": {}, "files": "modified floors.json", "later": None, "check": [], "refused": ""}


@pytest.fixture
def here(pubtest_ctx, tmp_path):
    pubtest_ctx.directory = tmp_path
    return tmp_path


@given("the floors pull request as this run made it")
def made(pull):
    pull["now"] = {"state": "open", "commits": 1, "changed_files": 1, "base": {"ref": "main"},
                   "head": {"ref": "pubfleet-floors-now", "sha": "a1", "repo": {"full_name": REPO}}}


def put(pull, field, value):
    if field == "files":
        pull["files"] = value
        return
    at = pull["now"]
    *way, last = field.split(".")
    for step in way:
        at = at[step]
    at[last] = value


@given(parsers.re(r"its (?P<field>[\w.]+) is (?P<value>.+) the second time it is read"))
def later(pull, field, value):
    pull["later"] = {**pull["now"], field: json.loads(value)}


@given(parsers.re(r"its (?P<field>[\w.]+) is (?P<value>(?!.*second time).+)"))
def its(pull, field, value):
    put(pull, field, json.loads(value))


@given(parsers.parse('its check answers "{answers}"'))
def check(pull, answers):
    pull["check"] = ["" if a == "nothing yet" else a for a in answers.split(", ")]


@given(parsers.parse('GitHub refuses the merge, saying "{text}"'))
def refuses(pull, text):
    pull["refused"] = text


@when("the floors pull request is merged")
def merged(pull, here, pubtest_ctx, tmp_path, monkeypatch):
    answers = [{"args": f"api repos/{REPO}/pulls/9", "stdout": json.dumps(pull["now"])}]
    if pull["later"]:
        answers.append({"args": f"api repos/{REPO}/pulls/9", "stdout": json.dumps(pull["later"])})
    answers += [{"args": f"api repos/{REPO}/pulls/9/files *", "stdout": pull["files"] + "\n"},
                {"args": f"{RUN}?head_sha=a1*", "stdout": "77\n"},
                {"args": "api -X PUT *", "exit": 1 if pull["refused"] else 0, "stderr": pull["refused"] + "\n"}]
    answers += [{"args": f"{RUN}/77/jobs *", "stdout": f"{state}\n"} for state in pull["check"]]
    standins(pubtest_ctx, tmp_path).add_turns("gh", answers)
    for name, value in {"REPO": REPO, "BRANCH": "pubfleet-floors-now", "INTERVAL": "0.1",
                        # bash counts whole seconds, so 1 can be over at once: only for what never merges
                        "WAIT": "5" if "success" in pull["check"] and not pull["refused"] else "1"}.items():
        monkeypatch.setenv(name, value)
    run_command(pubtest_ctx, f"{ROOT}/bin/floors-merge 9 a1", None)


def merges(pubtest_ctx):
    return [r for r in pubtest_ctx.standins.runs("gh") if "PUT" in r]


@then("it was merged at this run's commit")
def merged_at(pubtest_ctx):
    assert merges(pubtest_ctx) == [["api", "-X", "PUT", f"repos/{REPO}/pulls/9/merge", "-f", "sha=a1",
                                    "-f", "merge_method=merge"]]


@then("nothing was merged")
def not_merged(pubtest_ctx):
    assert merges(pubtest_ctx) == []


# --- bin/floors-pull: release-state's answers, main's floors.json last ---

READ = '{"version": 1, "floors": []}\n'
PULLS = f"api repos/{REPO}/pulls"


@pytest.fixture
def state_repo():
    return {"floors": {"stdout": ""}, "open": ""}


@given("main's floors.json is the one this run read")
def unmoved(state_repo):
    blob = f"blob {len(READ)}\0{READ}".encode()
    state_repo["floors"] = {"stdout": hashlib.sha1(blob, usedforsecurity=False).hexdigest() + "\n"}


@given("main's floors.json changed after this run read it")
def changed_since(state_repo):
    state_repo["floors"] = {"stdout": "0" * 40 + "\n"}


@given("main's floors.json can't be read")
def unreadable(state_repo):
    state_repo["floors"] = {"exit": 1, "stderr": "HTTP 502\n"}


@given(parsers.parse("an earlier hour left {what}"))
def earlier(state_repo, what):
    state_repo["open"] = {"a pull request": "9\n", "no pull request": ""}[what]


def floors_pull(pubtest_ctx, tmp_path, monkeypatch, state_repo, *args):
    standins(pubtest_ctx, tmp_path).add_turns("gh", [
        {"args": f"api repos/{REPO}/git/ref/heads/main *", "stdout": "m1\n"},
        {"args": f"api repos/{REPO}/git/ref/heads/pubfleet-floors-now"},
        {"args": f"api repos/{REPO}/contents/floors.json?ref=m1 *", **state_repo["floors"]},
        {"args": "api -X PUT *", "stdout": "c1\n"},
        {"args": f"{PULLS}?head=Sustenaut:pubfleet-floors-now&state=open *", "stdout": state_repo["open"]},
        {"args": f"api -X POST repos/{REPO}/pulls *", "stdout": "9\n"},
        {"args": "api -X PATCH *"}])
    monkeypatch.setenv("REPO", REPO)
    monkeypatch.setenv("BRANCH", "pubfleet-floors-now")
    run_command(pubtest_ctx, " ".join([f"{ROOT}/bin/floors-pull", *args]), None)


@when("the floors pull request is opened")
def opened(state_repo, here, pubtest_ctx, tmp_path, monkeypatch):
    (here / "read.json").write_text(READ)
    (here / "work").mkdir()
    (here / "work/floors.json").write_text("{}\n")
    (here / "work/body.md").write_text("Floors.\n")
    floors_pull(pubtest_ctx, tmp_path, monkeypatch, state_repo, "open", f"{here}/read.json", f"{here}/work")


@when("a quiet hour ends")
def quiet(state_repo, here, pubtest_ctx, tmp_path, monkeypatch):
    floors_pull(pubtest_ctx, tmp_path, monkeypatch, state_repo, "close")


def writes(pubtest_ctx):
    return [" ".join(r) for r in pubtest_ctx.standins.runs("gh") if "-X" in r]


@then("release-state was only read")
def only_read(pubtest_ctx):
    assert writes(pubtest_ctx) == []


@then(parsers.parse('the branch was made from main at "{main}", and floors.json written over the one read'))
def from_main(pubtest_ctx, state_repo, main):
    moved, put_, *_ = writes(pubtest_ctx)
    assert f"heads/pubfleet-floors-now -f sha={main} " in moved
    assert f"-f sha={state_repo['floors']['stdout'].strip()} " in put_


OPEN = {"nothing": [], "wave": [{"kind": "wave", "id": "w", "state": "approved", "since": "t"}],
        "run": [{"kind": "run", "id": "r", "state": "running", "since": "t"}]}


@given(parsers.parse('the engine answers "{answers}"'))
def engine(here, pubtest_ctx, tmp_path, answers, monkeypatch):
    standins(pubtest_ctx, tmp_path).add_turns("curl", [
        {"args": "*/busy", "exit": 22} if a == "silence" else
        {"args": "*/busy", "stdout": json.dumps({"format": "busy/1", "busy": bool(OPEN[a]), "open": OPEN[a]})}
        for a in answers.split(", ")])
    monkeypatch.setenv("INTERVAL", "0.1")
    monkeypatch.setenv("RETRY", "0.1")
    monkeypatch.setenv("WAIT", "1" if ", " in answers else "0")


@when("the security pass asks whether a wave is being cut")
def asks_engine(pubtest_ctx):
    run_command(pubtest_ctx, f"{ROOT}/bin/wait-for-wave https://engine", None)


def workflow(name):
    return yaml.safe_load((ROOT / ".github/workflows" / name).read_text())


@when("I read the security floors workflow", target_fixture="hourly")
def read_hourly():
    return workflow("security-floors.yml")


@then(parsers.parse('it runs one at a time in the group "{group}", apart from the nightly'))
def own_group(hourly, group):
    assert hourly["concurrency"] == {"group": group, "cancel-in-progress": False}
    assert workflow("fleet-nightly.yml")["concurrency"]["group"] != group


@then("only a dispatch starts it")
def dispatched(hourly):
    assert set(hourly[True]) == {"workflow_dispatch"}  # YAML 1.1 reads `on` as True


@then(parsers.parse('its write token is for "{repos}", with "{permissions}"'))
def write_token(hourly, repos, permissions):
    token = next(s for s in hourly["jobs"]["floors"]["steps"] if s.get("id") == "nightly")["with"]
    assert token["repositories"] == repos
    assert sorted(f"{k.removeprefix('permission-')}: {v}" for k, v in token.items()
                  if k.startswith("permission-")) == permissions.split(", ")


@then(parsers.parse('its write token is made after the step "{step}"'))
def token_after(hourly, step):
    ids = [s.get("id") for s in hourly["jobs"]["floors"]["steps"]]
    assert ids.index("nightly") > ids.index(step)


@then(parsers.re(r'it runs "(?P<command>.+)"$'))
def it_runs(hourly, command):
    runs = "\n".join(s.get("run", "") for s in hourly["jobs"]["floors"]["steps"])
    assert command.replace('\\"', '"') in runs


@when("I read the nightly's wait for a wave", target_fixture="wait")
def read_wait():
    return next(s for s in workflow("fleet-nightly.yml")["jobs"]["plan"]["steps"]
                if "wait-for-wave" in s.get("run", ""))


@then(parsers.parse('it is done if "{condition}"'))
def done_if(wait, condition):
    assert wait["if"] == condition
