Feature: Every pubfleet call here is one the locked pubfleet has
  Several steps go on when pubfleet fails, so a command or an option it no longer has could
  go unseen for many nights. `pubfleet --describe` lists what the locked one has.

  Scenario: The workflows and scripts call commands and options that are there
    When the locked pubfleet says what it has
    Then each pubfleet call in ".github/workflows" and "bin" names a command and its options
    And each that changes something outside the checkout says --yes

  Scenario Outline: The nightly's look at the variables tells a difference from a wrong call
    Given pubfleet ends with <code>, having said "o/r: X differs"
    When the nightly's step "The variables that differ" runs
    Then it <ends>, and says "<says>"
    And the message is given <given>

    Examples:
      | code | ends     | says                       | given           |
      | 0    | succeeds | Variables: same            | nothing         |
      | 1    | succeeds | Variables: differ          | o/r: X differs  |
      | 69   | succeeds | Variables: not all checked | o/r: X differs  |
      | 2    | fails    | ::error::pubfleet variables check ended with 2 | o/r: X differs |
