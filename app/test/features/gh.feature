Feature: gh, recorded and replayed
  A program a scenario runs is recorded once, through its shim, against a private
  repository made for the scenario in the GitHub test org, and replayed from the cassette
  with no gh and no GitHub.

  Scenario: gh reads a file of a repository
    Given the GitHub repository "o/r" holds:
      """
      {"README.md": "Read by gh\n"}
      """
    When gh reads "README.md" of "o/r"
    Then the result's "name" is "README.md"
    And the result's "path" is "README.md"
    And the result's "type" is "file"
    And the result's "text" includes "Read by gh"
