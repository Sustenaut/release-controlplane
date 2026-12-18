@board
Feature: The board's Version column, and what each grade's hover says
  A repository's Version is its release, or while the nightly app has a pull request open
  on it, from pubrules-nightly or pubrules-security, a link to that. The app finds those in
  one search of GitHub, as the reader app, kept for a minute; a board that can't read them
  shows each release. Each link opens in a new tab, with an external-link icon.

  A grade's hover is a small table that adds up to its letter: where it starts, one line
  for each check that took a notch, and the letter. A check that passed isn't listed, but
  for Delivery's pubrules line, which says the pin is the latest (✓) or how far behind it
  is.

  The searches GitHub answers here are faults put on github.board-read, not recordings: a
  recording needs the nightly app's pull request open in the GitHub test org. To record
  them: open a pubrules-nightly pull request as the nightly app in the SustenautTest org,
  drop the two reader scenarios' "integration answers" steps (the 403 stays a fault),
  run `./with-secrets node_modules/.bin/pubtest record` on them, and commit their
  cassettes to release-controlplane-data.

  Background:
    Given the site of "example-org", whose board shows a good and a bad repository
    And I am signed in as "me@example.org"
    And my access token is "release"

  Scenario: The board has one Version column, in place of Released and pubrules
    When I GET "/"
    Then the board has the columns "Repository, Overall, Version, Quality, Security, Delivery"
    And the answer does not include "<th>Released</th>"
    And the answer does not include "<th>pubrules</th>"

  Scenario: A repository with the nightly app's pull request open links to it
    Given the nightly app has pull request 123 open on "example-org/good", titled "Move to the latest pub* releases"
    When I GET "/"
    Then "example-org/good"'s version links "nightly #123" to "https://github.com/example-org/good/pull/123"
    And the answer does not include ">v1.0.0<"
    And "example-org/bad"'s version is "-"

  Scenario: Both of a repository's nightly pull requests are linked
    Given the nightly app has pull request 7 open on "example-org/good", titled "Move to the latest pub* releases"
    And the nightly app has pull request 8 open on "example-org/good", titled "Security fixes"
    When I GET "/"
    Then "example-org/good"'s version links "nightly #7" to "https://github.com/example-org/good/pull/7"
    And "example-org/good"'s version links "nightly #8" to "https://github.com/example-org/good/pull/8"

  Scenario: A nightly pull request's link opens in a new tab, with an external-link icon
    Given the nightly app has pull request 123 open on "example-org/good", titled "Move to the latest pub* releases"
    When I GET "/"
    Then "example-org/good"'s link to "https://github.com/example-org/good/pull/123" opens in a new tab, with an external-link icon

  Scenario: With no nightly pull request open, the version is the release
    Given the nightly app has no pull request open
    When I GET "/"
    Then "example-org/good"'s version is "v1.0.0"

  Scenario: When the search fails, the board shows each release and says nothing of it
    Given the nightly pull requests can't be read, GitHub saying "GitHub said 403"
    When I GET "/"
    Then the answer is 200
    And "example-org/good"'s version is "v1.0.0"
    And the answer does not include "403"

  Scenario: The nightly search is made once a minute at most
    Given the nightly app has no pull request open
    And I have looked at "/"
    And 59 seconds pass
    When I GET "/"
    Then "the nightly search" was tried 1 time

  Scenario: The reader finds the nightly pull requests in one search, as github.board-read
    Given the time is "2026-12-15T10:00:00Z"
    And GitHub gives an installation's token until "2026-12-15T11:00:00Z"
    And the "github.board-read" integration answers "GET /search/issues" with 200 and:
      """
      {"total_count": 1, "items": [{"number": 123, "title": "Move to the latest pub* releases",
        "html_url": "https://github.com/example-org/good/pull/123",
        "repository_url": "https://api.github.com/repos/example-org/good"}]}
      """
    And the nightly reader
    When the reader reads the nightly pull requests
    Then the result is:
      """
      [{"repo": "example-org/good", "number": 123, "title": "Move to the latest pub* releases", "url": "https://github.com/example-org/good/pull/123"}]
      """
    And the call records are:
      | plugin            | operation   |
      | github.app-token  | mint-in-app |
      | github.board-read | read        |

  Scenario: The search asks for the nightly app's open pull requests, with a token for Pull requests read only
    Given the time is "2026-12-15T10:00:00Z"
    And GitHub gives an installation's token until "2026-12-15T11:00:00Z"
    And the "github.board-read" integration answers "GET /search/issues" with 200 and:
      """
      {"total_count": 0, "items": []}
      """
    And the nightly reader
    When the reader reads the nightly pull requests
    And what was asked of GitHub is listed
    Then the result is:
      """
      [{"request": "POST /app/installations/11/access_tokens", "by": "the app", "sent": {"permissions": {"pull_requests": "read"}}},
       {"request": "GET /search/issues?q=is%3Apr%20is%3Aopen%20org%3Aexample-org%20author%3Aapp%2Fsustenaut-nightly%20head%3Apubrules-nightly%20head%3Apubrules-security&per_page=100", "by": "the installation"}]
      """

  Scenario: GitHub refusing the search is an error, and the board shows each release
    Given the time is "2026-12-15T10:00:00Z"
    And GitHub gives an installation's token until "2026-12-15T11:00:00Z"
    And the "github.board-read" integration answers "GET /search/issues" with 403 and:
      """
      {"message": "Resource not accessible by integration"}
      """
    And the site reads the nightly pull requests from GitHub
    When I GET "/"
    Then the answer is 200
    And "example-org/good"'s version is "v1.0.0"
    And "example-org/bad"'s version is "-"

  Scenario: A hover lists where the grade starts, each check that took a notch, and the letter
    Given "example-org/bad"'s quality grade is:
      """
      {"letter": "D", "start": {"letter": "B", "text": "SonarQube Cloud: reliability A, maintainability B"},
       "steps": [{"text": "ruff has findings on main: lint failed", "delta": -1, "facts": ["ci"]},
                 {"text": "3 open CodeQL alerts", "delta": -1, "facts": ["codeql"]}]}
      """
    When I GET "/"
    Then "example-org/bad"'s Quality hover is:
      | SonarQube Cloud: reliability A, maintainability B | B   |
      | ruff has findings on main: lint failed            | −1  |
      | 3 open CodeQL alerts                              | −1  |
      |                                                   | = D |

  Scenario: Checks that passed, and notes that took no notch, aren't listed
    Given "example-org/good"'s security grade is:
      """
      {"letter": "A", "start": {"letter": "A", "text": "SonarQube Cloud: security A"},
       "steps": [{"text": "Secret scanning: not available on a private repository without GitHub Advanced Security", "delta": 0, "facts": ["secret_protection"]}]}
      """
    When I GET "/"
    Then "example-org/good"'s Security hover is:
      | SonarQube Cloud: security A | A   |
      |                             | = A |
    And the answer does not include "not available on a private repository"

  Scenario: Delivery says the pubrules pin is the latest with a ✓, and lists no other passed check
    Given the board's latest pubrules is "0.59.0"
    And "example-org/good" pins pubrules "0.59.0"
    And "example-org/good"'s delivery grade is:
      """
      {"letter": "A", "start": {"letter": "A", "text": "Start at A"}, "steps": []}
      """
    When I GET "/"
    Then "example-org/good"'s Delivery hover is:
      | Start at A      | A   |
      | pubrules 0.59.0 ✓ |     |
      |                 | = A |

  Scenario: Delivery shows a pubrules pin behind as an arrow to the latest, counted once
    Given the board's latest pubrules is "0.59.0"
    And "example-org/bad" pins pubrules "0.58.0"
    And "example-org/bad"'s delivery grade is:
      """
      {"letter": "C", "start": {"letter": "A", "text": "Start at A"},
       "steps": [{"text": "pubrules 0.58.0, latest 0.59.0", "delta": -1, "facts": ["pins", "latest"]},
                 {"text": "2 open issues", "delta": -1, "facts": ["issues"]}]}
      """
    When I GET "/"
    Then "example-org/bad"'s Delivery hover is:
      | Start at A               | A   |
      | pubrules 0.58.0 → 0.59.0 | −1  |
      | 2 open issues            | −1  |
      |                          | = C |

  Scenario: pubrel behind keeps its own line, with pubrules current
    Given the board's latest pubrules is "0.59.0"
    And "example-org/good" pins pubrules "0.59.0"
    And "example-org/good"'s delivery grade is:
      """
      {"letter": "B", "start": {"letter": "A", "text": "Start at A"},
       "steps": [{"text": "pubrel 0.6.0, latest 0.7.0", "delta": -1, "facts": ["pins", "latest"]}]}
      """
    When I GET "/"
    Then "example-org/good"'s Delivery hover is:
      | Start at A           | A   |
      | pubrules 0.59.0 ✓    |     |
      | pubrel 0.6.0 → 0.7.0 | −1  |
      |                      | = B |

  Scenario: pubrules and pubrel both behind are one notch, as the board counts them
    Given "example-org/bad" pins pubrules "0.58.0"
    And "example-org/bad"'s delivery grade is:
      """
      {"letter": "B", "start": {"letter": "A", "text": "Start at A"},
       "steps": [{"text": "pubrules 0.58.0, latest 0.59.0; pubrel 0.6.0, latest 0.7.0", "delta": -1, "facts": ["pins", "latest"]}]}
      """
    When I GET "/"
    Then "example-org/bad"'s Delivery hover is:
      | Start at A               | A   |
      | pubrules 0.58.0 → 0.59.0 | −1  |
      | pubrel 0.6.0 → 0.7.0     |     |
      |                          | = B |

  Scenario Outline: A repository pinning itself, or nothing, has no pubrules line
    Given the board's latest pubrules is "0.59.0"
    And "example-org/good" pins pubrules "<pinned>"
    And "example-org/good"'s delivery grade is:
      """
      {"letter": "A", "start": {"letter": "A", "text": "Start at A"}, "steps": []}
      """
    When I GET "/"
    Then "example-org/good"'s Delivery hover is:
      | Start at A | A   |
      |            | = A |

    Examples:
      | pinned |
      | itself |
      | -      |
