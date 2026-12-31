"""Steps for wave-update.yml (wave_update.feature): the workflow read as YAML, and its one script run with
a stand-in for gh."""

import json
import os
import re
import subprocess
from pathlib import Path

import yaml
from pytest_bdd import given, parsers, scenarios, then, when

scenarios("wave_update.feature")

WORKFLOW = Path(__file__).resolve().parents[2] / ".github/workflows/wave-update.yml"


def read() -> dict:
    return yaml.safe_load(WORKFLOW.read_text())


@when("I read the wave update workflow", target_fixture="workflow")
def workflow():
    return read()


@then("only a dispatch with a wave, a tier, the updates and the versions starts it")
def dispatched(workflow):
    assert set(workflow[True]) == {"workflow_dispatch"}  # YAML 1.1 reads `on` as True
    inputs = workflow[True]["workflow_dispatch"]["inputs"]
    assert set(inputs) == {"wave", "tier", "updates", "versions"} and all(i["required"] for i in inputs.values())


@then("its name is the wave's and the tier's")
def named(workflow):
    assert workflow["run-name"] == "Version updates ${{ inputs.wave }}, tier ${{ inputs.tier }}"


@then("it calls pubfleet's wave-update.yml at a release tag")
def called(workflow):
    assert re.fullmatch(r"Sustenaut/pubfleet/\.github/workflows/wave-update\.yml@v\d+\.\d+\.\d+", workflow["jobs"]["update"]["uses"])


@given(parsers.parse('state.json marks "{one}" and "{other}" for the merge queue, and lists "{two}"'))
def state(tmp_path, one, other, two):
    (tmp_path / "answer").write_text(json.dumps({"owner": "Sustenaut", "repos": {
        one: {"queue": True}, other: {"queue": True}, two: {"govern": True}}, "automerge": {"terraform": True, "secret": True}}))


@given("state.json has another shape")
def no_state(tmp_path):
    (tmp_path / "answer").write_text('{"owner": "Sustenaut", "repos": ["secret"]}')


@when(parsers.parse('the wave update reads it for "{one}" and "{two}"'), target_fixture="ran")
def reads(tmp_path, one, two):
    gh = tmp_path / "gh"
    gh.write_text(f'#!/bin/sh\ncat "{tmp_path}/answer"\n')
    gh.chmod(0o755)
    [step] = [s for s in read()["jobs"]["state"]["steps"] if "run" in s]
    updates = json.dumps([{"repository": f"Sustenaut/{name}", "sha": "a" * 40} for name in (one, two)])
    return subprocess.run(["bash", "-e", "-c", step["run"]], cwd=tmp_path, capture_output=True, text=True, check=False, env={
        **os.environ, "PATH": f"{tmp_path}:{os.environ['PATH']}", "UPDATES": updates, "GITHUB_OUTPUT": str(tmp_path / "output")})


@then(parsers.parse('it hands on the queue of "{one}" alone, with the automerge switch for Terraform'))
def hands_on(tmp_path, ran, one):
    assert ran.returncode == 0, ran.stderr
    assert json.loads((tmp_path / "output").read_text().removeprefix("state=")) == {
        "queue": [f"Sustenaut/{one}"], "automerge": {"terraform": True}}


@then("it stops there, without a word of the file")
def stops(tmp_path, ran):
    assert ran.returncode != 0 and not (tmp_path / "output").exists()
    assert "secret" not in ran.stdout + ran.stderr and "state.json can't be read" in ran.stdout
