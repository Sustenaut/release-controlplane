Feature: The fleet nightly ends with one Slack message
  pubfleet's nightly hands its own message over as an output, and the nightly's message
  job adds what this repository's jobs have to say and sends the one (bin/nightly-message).

  Scenario: A quiet night is pubfleet's message alone
    Given pubfleet's message is "*Nightly*: 30 merged"
    When the nightly's message is written
    Then it reads "*Nightly*: 30 merged"

  Scenario: What failed here, what waits in release-state and what differs come after it
    Given pubfleet's message is "*Nightly*: 30 merged"
    And the job "advisories" failed
    And release-state's pull request "<u|#9>: Advisory floors from OSV" waits
    And the variables check printed "o/r: X differs" and "  a detail"
    When the nightly's message is written
    Then it reads "*Nightly*: 30 merged / *Failed jobs*: advisories / *For you, in release-state* / • <u|#9>: Advisory floors from OSV / *GitHub variables differ from release-state, or couldn't be checked*. Nothing was put back. / o/r: X differs"

  Scenario: A failure pubfleet's message already tells is not told twice
    Given pubfleet's message is "*Nightly*: 1 failed"
    And the job "sustenaut" failed
    When the nightly's message is written
    Then it reads "*Nightly*: 1 failed"

  Scenario: A night that stopped before the repositories still says so
    Given the job "plan" failed
    When the nightly's message is written
    Then it reads "*Nightly* (all). <https://run|The run> / *Failed jobs*: plan"

  Scenario Outline: A security pass that <did> says <said>
    Given the passes are "security"
    And pubfleet's message is "<message>"
    When the nightly's message is written
    Then it reads "<reads>"

    Examples:
      | did               | said    | message                                | reads                                    |
      | changed nothing   | nothing | *Nightly*: 0 merged                    |                                          |
      | merged something  | so      | *Nightly*: 1 merged / *Merged*: auth   | *Nightly*: 1 merged / *Merged*: auth     |

  Scenario: One message, from the message job, after every other job
    When I read the nightly workflow
    Then only the "message" job has the Slack secrets
    And the "message" job waits for every other job, whatever each did
    And the message never goes to the log
