Feature: The nightly adds the repositories release-state lacks, by a pull request
  A repository missing from release-state's state.json is never protected by its
  nightly apply. The nightly's discover job runs pubfleet state --discover and opens
  (or remakes) a pull request on release-state's pubfleet-discover branch.

  Scenario: The discover job's pull request token reaches only release-state
    When I read the nightly workflow's "discover" job
    Then its nightly app token is limited to the repositories "release-state"
    And its nightly app token asks for "contents" "write" and "pull-requests" "write"

  Scenario: The discover job runs pubfleet's discover with a pull request body
    When I read what the nightly's discover step runs
    Then the result includes "pubfleet state --discover --body body.md state.json"
    And the result includes "[ \"$added\" != 0 ] || exit 0"

  Scenario: The discover job prints only the count
    # This repository is public; state.json may name private repositories.
    When I read what the nightly's discover step runs
    Then the result does not include "cat "
    And the result does not include "body.md >>"
