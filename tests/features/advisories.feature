Feature: The nightly's advisories pass proposes floors from OSV, by a pull request
  bin/floors-advisories checks out the lock files of every repository release-state
  governs, runs pubfleet floors advisories, propose and prune on a copy of
  release-state's floors.json, and writes the pull request's body. The advisories job
  runs it with passes all or advisories, and opens, remakes or closes the pull request
  on release-state's pubfleet-floors branch. This repository is public; state.json may
  name private repositories.

  # --- The script, with real git and a stand-in pubfleet ------------------------------

  Scenario: Every repository whose tree holds locks is handed to pubfleet, by number
    Given a scratch directory
    And the state governs "a" holding "package-lock.json, package.json, src/x.js"
    And the state governs "b" holding "README.md"
    And the state governs "c" holding "tests/requirements.lock, src/c.py"
    When the advisories pass runs
    Then it succeeds
    And it prints "Governed repositories: 3; with lock files: 2; without: 1; could not be checked out: 0"
    And "pubfleet" was run with "floors advisories --output found.json --checkout r1 --checkout r3 floors.json"
    And "pubfleet" was run with "floors prune --checkout r1 --checkout r3 floors.json"
    And "pubfleet" was run with "floors check --base base.json floors.json"
    And it does not print "Sustenaut/a"
    And it prints "changed=no"

  Scenario: Only the lock files and what sits beside them are checked out
    Given a scratch directory
    And the state governs "a" holding "package-lock.json, package.json, src/x.js, web/package-lock.json, web/package.json, Cargo.lock"
    When the advisories pass runs
    Then it succeeds
    And checkout "r1" holds "Cargo.lock, package-lock.json, package.json, web/package-lock.json, web/package.json"

  Scenario: What is checked out is what pubrules reads locked copies from
    When I read the advisories pass's checkout patterns
    Then they name pubrules' Cargo and Python locks, and npm locks with their package.json

  Scenario: A repository that can't be cloned stops expiry, and the others are still asked about
    Given a scratch directory
    And the state governs "a" holding "Cargo.lock"
    And the state governs "gone" with no repository behind it
    When the advisories pass runs
    Then it succeeds
    And it prints "could not be checked out: 1"
    And "pubfleet" was run with "floors advisories --output found.json --checkout r1 floors.json"
    And "pubfleet" was not run with arguments matching "floors prune"
    And it prints "expiry skipped: 1 repositories could not be checked out"
    And the body says "Expiry was skipped: 1 governed repositories could not be checked out"
    And the alerts hold "expiry skipped: 1 repositories could not be checked out"

  Scenario: The hourly check only adds floors, whose fix is old enough
    Given a scratch directory
    And the state governs "a" holding "Cargo.lock"
    And the state governs "gone" with no repository behind it
    When the advisories pass runs, only to add
    Then it succeeds
    And "pubfleet" was run with "floors advisories --output found.json --ready --checkout r1 floors.json"
    And "pubfleet" was not run with arguments matching "floors prune"
    And it does not print "expiry skipped"
    And the body says "It merges by itself once `state / valid` is green"

  Scenario: pubfleet failing fails the pass
    Given a scratch directory
    And the state governs "a" holding "Cargo.lock"
    And pubfleet fails on "advisories", saying "pubfleet: r1 was handed in with no locked copy; check its checkout"
    When the advisories pass runs
    Then it fails
    And stderr mentions "check its checkout"

  Scenario: pubfleet's alert lines reach the body and the alerts, and a missing floors.json starts empty
    Given a scratch directory
    And the state governs "a" holding "Cargo.lock"
    And pubfleet prints on "advisories":
      """
      alert: OSV-2026-1 (npm semver, other): its source may not propose a floor
      proposing: 0 advisories in found.json
      """
    And release-state has no floors.json
    When the advisories pass runs
    Then it succeeds
    And the body says "- alert: OSV-2026-1 (npm semver, other): its source may not propose a floor"
    And the body says "Nothing applies until a person merges this"
    And the alerts hold "alert: OSV-2026-1 (npm semver, other): its source may not propose a floor"
    And the base floors file is empty

  Scenario: With the real pubfleet, an advisory becomes a floor and a floor no copy needs expires
    # pubfleet from this repository's lock; OSV's answers are a hand-written integrations
    # cassette, from OSV's documented API, until the laptop recording makes them real.
    Given a scratch directory
    And the state governs "a" holding "tests/requirements.lock"
    And "a"'s tests/requirements.lock holds "urllib3==2.5.0"
    And release-state's floors.json has npm minimatch from 11.0.10 for GHSA-minimatch
    And OSV knows PYSEC-2026-9 for urllib3 below 2.6.0, and GHSA-minimatch as standing
    When the advisories pass runs with the real pubfleet
    Then it succeeds
    And it prints "added: pypi urllib3 from 2.6.0 (PYSEC-2026-9)"
    And it prints "expired: npm minimatch 11.0.10 (GHSA-minimatch)"
    And it prints "changed=yes"
    And the body says "- pypi urllib3: added from 2.6.0"
    And the body says "- npm minimatch: expired (was from 11.0.10)"

  # --- The workflow ----------------------------------------------------------------------

  Scenario: The advisories job runs with all or advisories, and the other jobs leave advisories alone
    When I read the nightly workflow's "advisories" job
    Then it runs only when the passes are one of "all, advisories"
    And the nightly may be dispatched with passes "all, security, updates, advisories", "all" by default
    And the "sustenaut" job does not run when the passes are "advisories"

  Scenario Outline: The <job> job runs with all or updates
    When I read the nightly workflow's "<job>" job
    Then it runs only when the passes are one of "all, updates"

    Examples:
      | job       |
      | discover  |
      | pubrules  |

  Scenario: The advisories job's pull request token reaches only release-state
    When I read the nightly workflow's "advisories" job
    Then its nightly app token is limited to the repositories "release-state"
    And its nightly app token asks for "contents" "write" and "pull-requests" "write"

  Scenario: The advisories job turns alerts into warnings and keeps the pull request on pubfleet-floors
    When I read what the advisories job runs
    Then the result includes "bin/floors-advisories state.json floors.json --work work"
    And the result includes "echo \"::warning::$line\""
    And the result includes "BRANCH: pubfleet-floors"
    And the result includes "-f state=closed"
    And the result does not include "cat state.json"
