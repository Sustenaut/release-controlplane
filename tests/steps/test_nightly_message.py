"""Steps for the nightly's one message: bin/nightly-message, and the job that sends it."""

from __future__ import annotations

import json
import os
import subprocess
from pathlib import Path

import pytest
import yaml
from pytest_bdd import given, parsers, scenarios, then, when

scenarios("nightly_message.feature")

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture
def night(tmp_path):
    needs = {job: {"result": "success"} for job in ("plan", "sustenaut", "discover", "pubrules", "advisories")}
    return {"dir": tmp_path, "message": "", "needs": needs}


@given(parsers.parse('pubfleet\'s message is "{text}"'))
def pubfleet_message(night, text):
    night["message"] = text.replace(" / ", "\n")


@given(parsers.parse('the passes are "{passes}"'))
def passes_are(night, passes):
    night["passes"] = passes


@given(parsers.parse('the job "{job}" failed'))
def job_failed(night, job):
    night["needs"][job]["result"] = "failure"


@given(parsers.parse('release-state\'s pull request "{line}" waits'))
def pull_waits(night, line):
    (night["dir"] / "pulls.txt").write_text(line + "\n")


@given(parsers.parse('the variables check printed "{line}" and "{detail}"'))
def variables_differ(night, line, detail):
    (night["dir"] / "variables.txt").write_text(f"{line}\n{detail}\n")


@when("the nightly's message is written", target_fixture="written")
def written(night):
    env = {**os.environ, "MESSAGE": night["message"], "NEEDS": json.dumps(night["needs"]), "PASSES": night.get("passes", "all"),
           "RUN_URL": "https://run", "PULLS": "pulls.txt", "VARIABLES": "variables.txt"}
    return subprocess.run([str(ROOT / "bin" / "nightly-message")], cwd=night["dir"], env=env,
                          capture_output=True, text=True, check=True).stdout


@then(parsers.re(r'it reads "(?P<text>.*)"$'))
def reads(written, text):
    assert written.splitlines() == (text.split(" / ") if text else []), written


@when("I read the nightly workflow", target_fixture="jobs")
def jobs():
    return yaml.safe_load((ROOT / ".github/workflows/fleet-nightly.yml").read_text())["jobs"]


@then(parsers.parse('only the "{name}" job has the Slack secrets'))
def slack_once(jobs, name):
    assert [job for job, body in jobs.items() if "SLACK" in json.dumps(body)] == [name]


@then(parsers.parse('the "{name}" job waits for every other job, whatever each did'))
def last(jobs, name):
    assert set(jobs[name]["needs"]) == set(jobs) - {name}
    assert jobs[name]["if"] == "!cancelled()"


@then("the message never goes to the log")
def not_logged(jobs):
    send = jobs["message"]["steps"][-1]["run"]
    assert "nightly-message > message.txt" in send and "cat message.txt" not in send and "tee" not in send
