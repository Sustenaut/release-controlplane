"""Steps for the floors the nightly is handed: what the workflow file runs, read as YAML."""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

import yaml
from pytest_bdd import given, parsers, scenarios, then, when

scenarios("nightly_floors.feature")

ROOT = Path(__file__).resolve().parents[2]


def _jobs():
    return yaml.safe_load((ROOT / ".github/workflows/fleet-nightly.yml").read_text())["jobs"]


@when("I read what the nightly's floors step runs")
def floors_run(ctx):
    ctx.attempt(lambda: next(s for s in _jobs()["plan"]["steps"] if s.get("id") == "floors")["run"])


@then(parsers.parse('its input "{name}" is "{value}"'))
def its_input(ctx, name, value):
    assert ctx.result["with"][name] == value


@when(parsers.parse('I read the nightly workflow\'s "{name}" job'))
def nightly(ctx, name):
    ctx.attempt(lambda: _jobs()[name])


def _workflow():
    return yaml.safe_load((ROOT / ".github/workflows/fleet-nightly.yml").read_text())


@then(parsers.parse('the nightly may be dispatched with passes "{options}", "{default}" by default'))
def dispatched_passes(options, default):
    passes = _workflow()[True]["workflow_dispatch"]["inputs"]["passes"]
    assert passes["options"] == options.split(", ") and passes["default"] == default


@then("the run is named after its passes, one run at a time")
def named_and_serial():
    data = _workflow()
    assert data["run-name"] == "nightly (${{ inputs.passes || 'all' }})"
    assert data["concurrency"] == {"group": "fleet-nightly", "cancel-in-progress": False}


ANSWERS = {
    "two rules": """printf '{\\n "rules": {"a": 1,\\n "b": 2}}\\n'""",
    "HTTP 404": "echo 'gh: Not Found (HTTP 404)' >&2; exit 1",
    "HTTP 502": "echo 'gh: Bad gateway (HTTP 502)' >&2; exit 1",
    "no JSON": "echo '<html>'",
}


@given(parsers.parse("release-state answers {answer} for healing.json"))
def healing_answer(tmp_path, answer):
    gh = tmp_path / "bin" / "gh"
    gh.parent.mkdir()
    gh.write_text(f"#!/bin/bash\n{ANSWERS[answer]}\n")
    gh.chmod(0o755)


@when("the plan job reads the healing rules", target_fixture="healing")
def healing_read(tmp_path):
    run = next(s for s in _jobs()["plan"]["steps"] if s.get("id") == "healing")["run"]
    env = {"PATH": f"{tmp_path / 'bin'}:{os.environ['PATH']}", "GITHUB_OUTPUT": str(tmp_path / "output"),
           "GITHUB_STEP_SUMMARY": str(tmp_path / "summary")}
    # How GitHub runs a step that names no shell.
    done = subprocess.run(["bash", "-e", "-c", run], cwd=tmp_path, env=env, capture_output=True, text=True, check=False)
    assert done.returncode == 0, done.stderr
    return (tmp_path / "output").read_text(), done.stdout


@then(parsers.parse('the healing output is "{output}"'))
@then(parsers.re('the healing output is "(?P<output>)"'))
def healing_output(healing, output):
    assert healing[0] == f"healing={output}\n"


@then(parsers.parse("it warns {times:d} times"))
def healing_warns(healing, times):
    assert healing[1].count("::warning::") == times
