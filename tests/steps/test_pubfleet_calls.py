"""Steps holding each pubfleet call in the workflows and bin/ against `pubfleet --describe`."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

import yaml
from pytest_bdd import given, parsers, scenarios, then, when

scenarios("pubfleet_calls.feature")

ROOT = Path(__file__).resolve().parents[2]
# A call, up to what ends it: a pipe, a redirection, a list operator or a closing parenthesis.
CALL = re.compile(r"""(?:^|[\s(!/"])pubfleet"? (?P<said>[a-z-][^|>;&)]*)""")
OPTION = re.compile(r"(?<![\w-])--[a-z][a-z-]*")
# What a line of a workflow or script says about pubfleet, and doesn't run.
TELLS = ("#", "- name:", "description:", "echo ")
MESSAGE = re.compile(r"message=\"[^\"]*\"")


def calls(*directories):
    for path in (p for d in directories for p in sorted((ROOT / d).iterdir()) if p.is_file()):
        text = path.read_text(encoding="utf-8")
        if path.suffix != ".yml" and not text.startswith("#!/usr/bin/env bash"):
            continue  # a Python script's calls are lists of words: its own scenarios run them
        for line in MESSAGE.sub("", re.sub(r"\\\n\s*", "", text)).splitlines():
            if not line.lstrip().startswith(TELLS):
                yield from ((f"{path.name}: pubfleet {c['said']}", c["said"]) for c in CALL.finditer(line))


@when("the locked pubfleet says what it has", target_fixture="has")
def describe():
    program = Path(sys.executable).parent / "pubfleet"
    said = json.loads(subprocess.run([str(program), "--describe"], capture_output=True, text=True, check=True).stdout)
    found = {}

    def walk(those):
        for one in those:
            walk(one["commands"]) if one["commands"] else found.update({one["path"]: one})
    walk(said["commands"])
    return {"commands": found, "everywhere": {f for o in said["options"] for f in o["flags"]}}


def named(said, commands):
    return max((path for path in commands if f"{said} ".startswith(f"{path} ")), key=len, default=None)


@then(parsers.parse('each pubfleet call in "{one}" and "{other}" names a command and its options'), target_fixture="made")
def known(has, one, other):
    made, wrong = list(calls(one, other)), []
    for where, said in made:
        if (path := named(said, has["commands"])) is None:
            wrong.append(f"{where}: no such command")
            continue
        options = has["commands"][path]["options"]
        has_given = set(OPTION.findall(said))
        if more := has_given - has["everywhere"] - {f for o in options for f in o["flags"]}:
            wrong.append(f"{where}: no option {', '.join(sorted(more))}")
        wrong += [f"{where}: needs {o['flags'][-1]}" for o in options if o["required"] and not has_given & set(o["flags"])]
    assert made, "no call found"
    assert not wrong, "\n".join(wrong)
    return made


@then("each that changes something outside the checkout says --yes")
def agreed(has, made):
    silent = [where for where, said in made
              if has["commands"][named(said, has["commands"])]["writes"] in ("remote", "severe") and "--yes" not in said]
    assert not silent, silent


# --- The nightly's look at the variables ------------------------------------------------


@given(parsers.parse('pubfleet ends with {code:d}, having said "{said}"'))
def stand_ins(tmp_path, code, said):
    (tmp_path / "bin").mkdir()
    for name, body in {"gh": "echo '{}'", "pubfleet": f"echo '{said}'\nexit {code}"}.items():
        (tmp_path / "bin" / name).write_text(f"#!/bin/sh\n{body}\n", encoding="utf-8")
        (tmp_path / "bin" / name).chmod(0o755)


@when(parsers.parse('the nightly\'s step "{name}" runs'), target_fixture="ran")
def step_runs(tmp_path, name):
    jobs = yaml.safe_load((ROOT / ".github/workflows/fleet-nightly.yml").read_text(encoding="utf-8"))["jobs"]
    (step,) = [s for job in jobs.values() for s in job.get("steps", []) if s.get("name") == name]
    env = {"PATH": f"{tmp_path / 'bin'}:{os.environ['PATH']}", "GITHUB_STEP_SUMMARY": str(tmp_path / "summary.md")}
    return subprocess.run(["bash", "-e", "-c", step["run"]], cwd=tmp_path, env=env, capture_output=True, text=True, check=False)


@then(parsers.re('it (?P<how>succeeds|fails), and says "(?P<text>[^"]*)"'))
def step_ends(ran, how, text):
    assert (ran.returncode == 0) == (how == "succeeds") and text in ran.stdout.splitlines(), ran


@then(parsers.re("the message is given (?P<text>.+)"))
def given_to_message(tmp_path, text):
    assert (tmp_path / "variables.txt").read_text(encoding="utf-8").strip() == ("" if text == "nothing" else text)
