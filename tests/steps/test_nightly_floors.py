"""Steps for the floors the nightly is handed: what the workflow file runs, read as YAML."""

from __future__ import annotations

from pathlib import Path

import yaml
from pytest_bdd import parsers, scenarios, then, when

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


@then(parsers.parse('it runs only when the passes are not "{passes}"'))
def not_for(ctx, passes):
    assert ctx.result["if"] == f"(inputs.passes || 'all') != '{passes}'"
