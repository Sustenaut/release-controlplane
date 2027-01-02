"""Steps for the advisories pass: bin/floors-advisories run against real git repositories
in the scratch directory (FLOORS_GIT_BASE) and pubfleet as pubtest's stand-in; and the
nightly workflow's advisories job, read as YAML."""

from __future__ import annotations

import json
import os
import shlex
import subprocess
import sys
from pathlib import Path

import pytest
import yaml
from pubtest.steps.programs import run_command
from pubtest.steps.standins import standins
from pytest_bdd import given, parsers, scenarios, then, when

scenarios("advisories.feature")

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/fleet-nightly.yml"
GIT = {"GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.com", "GIT_COMMITTER_NAME": "t",
       "GIT_COMMITTER_EMAIL": "t@example.com"}


@pytest.fixture
def fleet():
    return {"repos": [], "fails": {}, "prints": {}, "floors": True}


def _origins(ctx) -> Path:
    return ctx.directory / "origins" / "Sustenaut"


def _install(fleet, ctx, tmp_path) -> None:
    state = {"owner": "Sustenaut", "repos": {n: {"board": True, "protect": True, "govern": True}
                                             for n in fleet["repos"]}}
    (ctx.directory / "state.json").write_text(json.dumps(state))
    repos = {"repositories": [{"repo": f"Sustenaut/{n}", "protect": True, "govern": True} for n in fleet["repos"]]}
    answers = [{"args": "state repos govern *", "stdout": json.dumps(repos) + "\n"}]
    for command, say in fleet["fails"].items():
        answers.append({"args": f"floors {command} *", "exit": 1, "stderr": say + "\n"})
    for command, out in fleet["prints"].items():
        answers.append({"args": f"floors {command} *", "stdout": out + "\n"})
    answers.append({"args": "*", "stdout": ""})
    standins(ctx, tmp_path).add_turns("pubfleet", answers)
    if fleet["floors"]:
        (ctx.directory / "floors.json").write_text(json.dumps({"version": 1, "floors": []}))


@given(parsers.parse('the state governs "{name}" holding "{files}"'))
def governs(fleet, pubtest_ctx, tmp_path, name, files):
    origin = _origins(pubtest_ctx) / f"{name}.git"
    for f in files.split(", "):
        (origin / f).parent.mkdir(parents=True, exist_ok=True)
        (origin / f).write_text("{}\n" if f.endswith(".json") else "x\n")
    env = {**GIT, "PATH": "/usr/bin:/bin", "HOME": str(tmp_path)}
    for argv in (["git", "init", "-q", "-b", "main"], ["git", "add", "-A"], ["git", "commit", "-qm", "files"]):
        subprocess.run(argv, cwd=origin, check=True, env=env)
    fleet["repos"].append(name)
    _install(fleet, pubtest_ctx, tmp_path)


@given(parsers.parse('the state governs "{name}" with no repository behind it'))
def governs_nothing(fleet, pubtest_ctx, tmp_path, name):
    fleet["repos"].append(name)
    _install(fleet, pubtest_ctx, tmp_path)


@given(parsers.parse('pubfleet fails on "{command}", saying "{text}"'))
def pubfleet_fails(fleet, pubtest_ctx, tmp_path, command, text):
    fleet["fails"][command] = text
    _install(fleet, pubtest_ctx, tmp_path)


@given(parsers.parse('pubfleet prints on "{command}":'))
def pubfleet_prints(fleet, pubtest_ctx, tmp_path, command, docstring):
    fleet["prints"][command] = docstring
    _install(fleet, pubtest_ctx, tmp_path)


@given("release-state has no floors.json")
def no_floors(fleet, pubtest_ctx, tmp_path):
    fleet["floors"] = False
    (pubtest_ctx.directory / "floors.json").unlink(missing_ok=True)
    _install(fleet, pubtest_ctx, tmp_path)


@when("the advisories pass runs, only to add")
def runs_adding(pubtest_ctx, monkeypatch):
    runs(pubtest_ctx, monkeypatch, "--add-only")


@when("the advisories pass runs")
def runs(pubtest_ctx, monkeypatch, *more):
    monkeypatch.setenv("FLOORS_GIT_BASE", "file://" + str(pubtest_ctx.directory / "origins"))
    monkeypatch.setenv("GIT_CONFIG_GLOBAL", "/dev/null")
    command = shlex.join([sys.executable, str(ROOT / "bin" / "floors-advisories"), "state.json", "floors.json",
                          "--work", "work", *more])
    run_command(pubtest_ctx, command, None)


@then(parsers.parse('checkout "{name}" holds "{files}"'))
def checkout_holds(pubtest_ctx, name, files):
    root = pubtest_ctx.directory / "work" / name
    got = sorted(p.relative_to(root).as_posix() for p in root.rglob("*") if p.is_file() and ".git" not in p.parts)
    assert got == sorted(files.split(", ")), got


@then(parsers.parse('the body says "{text}"'))
def body_says(pubtest_ctx, text):
    body = (pubtest_ctx.directory / "work" / "body.md").read_text()
    assert text in body, body


@then(parsers.parse('the alerts hold "{text}"'))
def alerts_hold(pubtest_ctx, text):
    alerts = (pubtest_ctx.directory / "work" / "alerts.txt").read_text().splitlines()
    assert text in alerts, alerts


@then("the base floors file is empty")
def base_empty(pubtest_ctx):
    assert json.loads((pubtest_ctx.directory / "work" / "base.json").read_text()) == {"version": 1, "floors": []}


@given(parsers.parse('"{name}"\'s tests/requirements.lock holds "{text}"'))
def lock_holds(pubtest_ctx, tmp_path, name, text):
    origin = _origins(pubtest_ctx) / f"{name}.git"
    (origin / "tests" / "requirements.lock").write_text(text + "\n")
    env = {**GIT, "PATH": "/usr/bin:/bin", "HOME": str(tmp_path)}
    for argv in (["git", "add", "-A"], ["git", "commit", "-qm", "lock"]):
        subprocess.run(argv, cwd=origin, check=True, env=env)


@given("release-state's floors.json has npm minimatch from 11.0.10 for GHSA-minimatch")
def minimatch_floor(pubtest_ctx):
    (pubtest_ctx.directory / "floors.json").write_text(json.dumps({"version": 1, "floors": [
        {"ecosystem": "npm", "package": "minimatch", "min": "11.0.10", "added": "2026-12-10",
         "advisories": [{"id": "GHSA-minimatch", "affected": [{"introduced": "10.0.0", "fixed": "11.0.10"}]}]}]}))


@given("OSV knows PYSEC-2026-9 for urllib3 below 2.6.0, and GHSA-minimatch as standing")
def osv_knows(pubtest_ctx, monkeypatch):
    osv = "https://api.osv.dev/v1"
    record = {"id": "PYSEC-2026-9", "affected": [{"package": {"ecosystem": "PyPI", "name": "urllib3"}, "ranges": [
        {"type": "ECOSYSTEM", "events": [{"introduced": "2.0.0"}, {"fixed": "2.6.0"}]}]}]}
    cassette = {"responses": {
        f"POST {osv}/querybatch": {"status": 200, "json": {"results": [{"vulns": [{"id": "PYSEC-2026-9"}]}]}},
        f"GET {osv}/vulns/PYSEC-2026-9": {"status": 200, "json": record},
        f"GET {osv}/vulns/GHSA-minimatch": {"status": 200, "json": {"id": "GHSA-minimatch", "affected": []}}}}
    path = pubtest_ctx.directory / "osv-cassette.json"
    path.write_text(json.dumps(cassette))
    monkeypatch.setenv("INTEGRATIONS_MODE", "replay")
    monkeypatch.setenv("INTEGRATIONS_CASSETTES", str(pubtest_ctx.directory))
    monkeypatch.setenv("INTEGRATIONS_CASSETTE", str(path))


@when("the advisories pass runs with the real pubfleet")
def runs_real(pubtest_ctx, monkeypatch, tmp_path):
    """The pubfleet beside the Python running this suite (the lock's), answering
    `state repos` and `floors` for real, in place of the stand-in."""
    standins(pubtest_ctx, tmp_path).remove("pubfleet")
    monkeypatch.setenv("PATH", f"{Path(sys.executable).parent}:{os.environ['PATH']}")
    runs(pubtest_ctx, monkeypatch)


# --- The workflow ------------------------------------------------------------------------

def _workflow():
    return yaml.safe_load(WORKFLOW.read_text())


@when(parsers.parse('I read the nightly workflow\'s "{name}" job'))
def nightly(ctx, name):
    ctx.attempt(lambda: _workflow()["jobs"][name])


@when("I read what the advisories job runs")
def advisories_run(ctx):
    job = _workflow()["jobs"]["advisories"]
    texts = [s.get("run", "") for s in job["steps"]] + [json.dumps(s.get("env", {})) for s in job["steps"]]
    ctx.attempt(lambda: "\n".join(texts).replace('"BRANCH": "pubfleet-floors"', "BRANCH: pubfleet-floors"))


@then(parsers.parse('it runs only when the passes are one of "{passes}"'))
def runs_for(ctx, passes):
    listed = json.dumps(passes.split(", "), separators=(",", ":"))
    assert ctx.result["if"] == f"contains(fromJSON('{listed}'), inputs.passes || 'all')", ctx.result["if"]


@then(parsers.parse('the nightly may be dispatched with passes "{options}", "{default}" by default'))
def dispatched_passes(options, default):
    passes = _workflow()[True]["workflow_dispatch"]["inputs"]["passes"]
    assert passes["options"] == options.split(", ") and passes["default"] == default


@then(parsers.parse('the "{job}" job does not run when the passes are "{passes}"'))
def not_when(job, passes):
    assert f"inputs.passes != '{passes}'" in _workflow()["jobs"][job]["if"]


def _token(job):
    return next(s for s in job["steps"] if s.get("id") == "nightly")["with"]


@then(parsers.parse('its nightly app token is limited to the repositories "{repos}"'))
def limited(ctx, repos):
    assert _token(ctx.result)["repositories"] == repos


@then(parsers.parse('its nightly app token asks for "{a}" "{a_level}" and "{b}" "{b_level}"'))
def asks(ctx, a, a_level, b, b_level):
    token = _token(ctx.result)
    assert {k: v for k, v in token.items() if k.startswith("permission-")} == {
        f"permission-{a}": a_level, f"permission-{b}": b_level}


@when("I read the advisories pass's checkout patterns")
def read_patterns(ctx):
    import importlib.machinery  # noqa: PLC0415
    import importlib.util  # noqa: PLC0415

    loader = importlib.machinery.SourceFileLoader("floors_advisories", str(ROOT / "bin" / "floors-advisories"))
    module = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(module)
    ctx.attempt(lambda: module.PATTERNS)


@then("they name pubrules' Cargo and Python locks, and npm locks with their package.json")
def patterns_follow_pubrules(ctx):
    """The sparse patterns against pubrules' own lock reader (pubrules.floors), so a
    lock pubrules starts reading is not left out of the checkout."""
    from pubrules import floors  # noqa: PLC0415

    wanted = {f"/{p.as_posix()}" for p in (*floors.CARGO_LOCKS, floors.PYTHON_LOCK)}
    wanted |= {floors.NPM_LOCK.name, "package.json"}
    assert wanted <= set(ctx.result), (wanted, ctx.result)
