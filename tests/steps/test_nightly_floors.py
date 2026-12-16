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
