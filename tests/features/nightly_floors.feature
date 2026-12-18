Feature: The nightly gets release-state's advisory floors
  The plan job reads release-state's floors.json with the reader app and hands it,
  compacted to one line, to pubfleet's nightly as its floors input, whose security
  pass raises each copy an advisory affects before the bumps run.

  Scenario: The plan job reads floors.json as the reader app and puts it on one line
    When I read what the nightly's floors step runs
    Then the result includes "repos/Sustenaut/release-state/contents/floors.json > floors.json"
    And the result includes "echo \"floors=$(jq -c . floors.json)\" >> \"$GITHUB_OUTPUT\""

  Scenario: No floors.json in release-state means no security pass, not a failed night
    When I read what the nightly's floors step runs
    Then the result includes "elif grep -q 'HTTP 404' error.txt; then"
    And the result includes "echo \"floors=\" >> \"$GITHUB_OUTPUT\""

  Scenario: Any other failure to read floors.json stops the run
    When I read what the nightly's floors step runs
    Then the result includes "exit 1"

  Scenario: The nightly is handed the floors the plan job read
    When I read the nightly workflow's "sustenaut" job
    Then its input "floors" is "${{ needs.plan.outputs.floors }}"
    And its input "repos" is "${{ needs.plan.outputs.Sustenaut }}"

  Scenario: The engine's dispatch picks the passes, and the nightly hands them on
    When I read the nightly workflow's "sustenaut" job
    Then its input "passes" is "${{ inputs.passes || 'all' }}"
    And the nightly may be dispatched with passes "all, security, updates", "all" by default
    And the run is named after its passes, one run at a time

  Scenario Outline: A security-only run leaves out the <job> job
    When I read the nightly workflow's "<job>" job
    Then it runs only when the passes are not "security"

    Examples:
      | job       |
      | discover  |
      | variables |
      | pubrules  |
