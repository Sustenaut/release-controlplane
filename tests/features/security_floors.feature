Feature: Every hour, new advisory floors reach release-state without a person
  security-floors.yml asks OSV about every locked version, adds or raises floors in
  release-state's floors.json, and merges that one pull request by itself. release-state
  also holds who has access and every repository's rules, so nothing else there may merge
  this way. The merge starts the security pass, which waits while a release wave is cut.

  # --- bin/floors-pull -----------------------------------------------------------------

  Scenario: The floors go on main as it is now, as one commit
    Given main's floors.json is the one this run read
    When the floors pull request is opened
    Then it succeeds
    And it prints "9 c1"
    And the branch was made from main at "m1", and floors.json written over the one read

  Scenario: A floor merged while OSV was asked is not undone
    Given main's floors.json changed after this run read it
    When the floors pull request is opened
    Then it succeeds
    And stderr mentions "floors.json changed on main while OSV was asked"
    And release-state was only read

  Scenario: A floors file that can't be read from main writes nothing
    Given main's floors.json can't be read
    When the floors pull request is opened
    Then it fails
    And release-state was only read

  Scenario Outline: A quiet hour <does>
    Given an earlier hour left <left>
    When a quiet hour ends
    Then it succeeds
    And <then>

    Examples:
      | does                                  | left               | then                                                |
      | closes what an earlier hour left open | a pull request     | it prints "Closed the floors pull request"          |
      | writes nothing when none is open      | no pull request    | release-state was only read                         |

  # --- bin/floors-merge ----------------------------------------------------------------

  Scenario: This run's own commit to floors.json merges once its check is green
    Given the floors pull request as this run made it
    And its check answers "nothing yet, success"
    When the floors pull request is merged
    Then it succeeds
    And it was merged at this run's commit

  Scenario Outline: A pull request with <what> is not merged
    Given the floors pull request as this run made it
    But its <field> is <value>
    And its check answers "success"
    When the floors pull request is merged
    Then it fails
    And it prints "<why>"
    And nothing was merged

    Examples:
      | what                    | field         | value                          | why                                            |
      | a second file           | changed_files | 2                              | it changes more than floors.json               |
      | another file alone      | files         | "modified state.json"          | it changes more than floors.json               |
      | floors.json taken away  | files         | "removed floors.json"          | it changes more than floors.json               |
      | someone else's commit   | head.sha      | "b2"                           | its head is not the commit this run made       |
      | a commit before this    | commits       | 2                              | it has more than this run's commit             |
      | another branch          | head.ref      | "access"                       | it is not an open one from pubfleet-floors-now |
      | a fork's branch         | head.repo     | {"full_name": "x/release-state"} | it is not an open one from pubfleet-floors-now |
      | no longer open          | state         | "closed"                       | it is not an open one from pubfleet-floors-now |

  Scenario: A pull request that grows a second file while its check runs is not merged
    Given the floors pull request as this run made it
    And its changed_files is 2 the second time it is read
    And its check answers "success"
    When the floors pull request is merged
    Then it fails
    And nothing was merged

  Scenario Outline: A check that <ends> merges nothing
    Given the floors pull request as this run made it
    And its check answers "<answer>"
    When the floors pull request is merged
    Then it fails
    And it prints "<why>"
    And nothing was merged

    Examples:
      | ends         | answer      | why                              |
      | fails        | failure     | state / valid ended failure      |
      | is cancelled | cancelled   | state / valid ended cancelled    |
      | never ends   | nothing yet | state / valid has not ended      |

  Scenario: What GitHub's own rule refuses stays open, with GitHub's reason
    Given the floors pull request as this run made it
    And its check answers "success"
    And GitHub refuses the merge, saying "Required status check integrations / scan is expected"
    When the floors pull request is merged
    Then it fails
    And it prints "Required status check integrations / scan is expected"

  # --- bin/wait-for-wave ---------------------------------------------------------------

  Scenario Outline: The security pass <does> while the engine has <what>
    Given the engine answers "<answers>"
    When the security pass asks whether a wave is being cut
    Then it succeeds
    And it prints "<says>"

    Examples:
      | does      | what                  | answers             | says                                                         |
      | starts    | nothing open          | nothing             | No wave is being cut.                                        |
      | starts    | only a run open       | run                 | No wave is being cut.                                        |
      | waits     | a wave open           | wave, nothing       | Held, open: wave (approved)                                  |
      | goes on   | a wave open too long  | wave                | The security pass goes ahead: after 0 minutes                |
      | goes on   | no answer             | silence             | three times in a row: going ahead                            |

  # --- The workflow --------------------------------------------------------------------

  Scenario: The hourly check has its own turn, and no schedule of GitHub's
    When I read the security floors workflow
    Then it runs one at a time in the group "security-floors", apart from the nightly
    And only a dispatch starts it

  Scenario: Its write token reaches release-state alone
    When I read the security floors workflow
    Then its write token is for "release-state", with "actions: read, contents: write, pull-requests: write"

  Scenario: Its write token is made after OSV is asked
    When I read the security floors workflow
    Then its write token is made after the step "floors"

  Scenario: It only adds floors, and merges only what it made
    When I read the security floors workflow
    Then it runs "bin/floors-advisories state.json floors.json --work work --add-only"
    And it runs "bin/floors-pull open floors.json work"
    And it runs "bin/floors-merge \"$pr\" \"$commit\""

  Scenario: Only the security pass alone waits for a wave
    When I read the nightly's wait for a wave
    Then it is done if "inputs.passes == 'security'"
