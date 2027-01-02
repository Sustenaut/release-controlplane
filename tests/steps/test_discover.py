"""Steps for the nightly's discover job: what the workflow file asks GitHub for, read as YAML."""

from __future__ import annotations

from pathlib import Path

import yaml
from pytest_bdd import parsers, scenarios, then, when

scenarios("discover.feature")

ROOT = Path(__file__).resolve().parents[2]


def _job():
    return yaml.safe_load((ROOT / ".github/workflows/fleet-nightly.yml").read_text())["jobs"]["discover"]


def _token(job):
    return next(s for s in job["steps"] if s.get("id") == "nightly")["with"]


@when("I read what the nightly's discover step runs")
def discover_run(ctx):
    ctx.attempt(lambda: next(s for s in _job()["steps"] if "state discover" in s.get("run", ""))["run"])


@then(parsers.parse('its nightly app token is limited to the repositories "{repos}"'))
def limited(ctx, repos):
    assert _token(ctx.result)["repositories"] == repos


@then(parsers.parse('its nightly app token asks for "{a}" "{a_level}" and "{b}" "{b_level}"'))
def asks(ctx, a, a_level, b, b_level):
    token = _token(ctx.result)
    assert token[f"permission-{a}"] == a_level
    assert token[f"permission-{b}"] == b_level
    assert not [k for k in token if k.startswith("permission-") and k not in (f"permission-{a}", f"permission-{b}")]


@when(parsers.parse('I read the nightly workflow\'s "{name}" job'))
def nightly(ctx, name):
    ctx.attempt(lambda: yaml.safe_load((ROOT / ".github/workflows/fleet-nightly.yml").read_text())["jobs"][name])
