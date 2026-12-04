@edits
Feature: An operator changing the state
  The site is example-org's, which saves its state through pubtest's fake "writer"
  service: what the site asked to save is what that service was sent, and its answer is
  what GitHub answered. An access token is the list of roles it grants; an operator holds
  "controller" too. What the state writer app asks GitHub itself replays each scenario's
  cassette, as in app.feature.

  Background:
    Given a fake "writer" service
    And the site of "example-org", saving its state through the "writer" service
    And I am signed in as "op@x.org"
    And my access token is "release,controller"
    And requests come from this site

  Scenario: An operator's state page is a form, with the repositories not in the state in grey
    When I GET "/state"
    Then the answer includes "<form method=\"post\" action=\"/state\">"
    And the answer includes "name=\"base\" value=\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\""
    And the answer includes "name=\"good.govern\""
    And the answer shows "class=\"absent\"" before "unlisted"
    And the answer includes "name=\"note\" required"

  Scenario: Someone not an operator sees no form
    Given I am signed in as "reader@x.org"
    And my access token is "release"
    When I GET "/state"
    Then the answer does not include "<form"
    And the answer does not include "unlisted"

  Scenario: An owner with no writer has no form
    Given the owner has no writer
    When I GET "/state"
    Then the answer does not include "<form"

  Scenario: A site that can't save has no form
    Given the site can't save
    When I GET "/state"
    Then the answer does not include "<form"

  Scenario: A save rewrites only the repository whose role changed, keeping its other keys
    Given the state on main is:
      """
      {"owner": "example-org", "repos": {
        "good": {"project": "tools", "board": true, "protect": true, "govern": false, "deploy": true,
                 "variables": {"ROUTES": {"default": "here"}}},
        "bad": {"board": true, "protect": true, "govern": false, "deploy": true}}}
      """
    And the "writer" service answers "POST /save" with 200 and:
      """
      {"status": "opened", "url": "https://github.com/x/pull/1", "autoMerge": "on"}
      """
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern bad |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
      | bad.govern    | on |
      | repo          | unlisted |
    Then the answer is 200
    And the "writer" service was sent:
      """
      {"owner": "example-org", "sha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "note": "Govern bad", "who": "op@x.org",
       "state": {"owner": "example-org", "repos": {
         "good": {"project": "tools", "board": true, "protect": true, "govern": false, "deploy": true,
                  "variables": {"ROUTES": {"default": "here"}}},
         "bad": {"board": true, "protect": true, "govern": true, "deploy": true}}}}
      """

  Scenario: A changed repository keeps the order of its keys
    Given the state on main is:
      """
      {"owner": "example-org", "repos": {
        "good": {"board": true, "deploy": true, "protect": true, "project": "tools", "govern": false},
        "bad": {"board": true, "protect": true, "govern": false}}}
      """
    When the state on main is made from the form, and the keys of "good" are listed:
      | repo          | good  |
      | good.board    | on    |
      | good.govern   | on    |
      | good.project  | tools |
    Then the result is:
      """
      ["board", "deploy", "protect", "project", "govern"]
      """

  Scenario: A repository joining the state goes after the ones already in it
    When the state is made from the form, with "good,bad,unlisted" visible, and its repositories are listed:
      | repo            | unlisted |
      | unlisted.board  | on       |
    Then the result is:
      """
      ["good", "bad", "unlisted"]
      """

  Scenario: A save that changes nothing opens no pull request
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Nothing |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
      | repo          | unlisted |
    Then the answer is 200
    And the answer includes "Nothing to change"
    And the "writer" service was asked nothing

  Scenario: A save opens a pull request with the new state, the note and who asked
    Given the "writer" service answers "POST /save" with 200 and:
      """
      {"status": "opened", "url": "https://github.com/x/pull/1", "autoMerge": "on"}
      """
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then the answer is 200
    And the answer includes "merges by itself"
    And the answer includes "github.com/x/pull/1"
    And the "writer" service was sent:
      """
      {"owner": "example-org", "sha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "note": "Govern good", "who": "op@x.org",
       "state": {"owner": "example-org", "repos": {
         "good": {"project": "tools", "board": true, "protect": true, "govern": true},
         "bad": {"board": true, "protect": true, "govern": false}}}}
      """

  Scenario Outline: What GitHub answered is said plainly
    Given the "writer" service answers "POST /save" with 200 and:
      """
      <answer>
      """
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then the answer is <status>
    And the answer includes "<words>"

    Examples:
      | answer                                                                                  | status | words                         |
      | {"status": "nothing to change"}                                                         | 200    | already says this             |
      | {"status": "stale", "path": "state.json", "url": "https://github.com/x/pull/1", "autoMerge": "on"} | 409    | changed while you were looking |
      | {"status": "opened", "url": "https://github.com/x/pull/1", "autoMerge": "merged"}        | 200    | It has merged                 |
      | {"status": "opened", "url": "https://github.com/x/pull/1", "autoMerge": "not allowed"}   | 200    | GitHub said: not allowed      |

  Scenario Outline: Only an operator may save
    Given I am signed in as "<who>"
    And my access token is "<roles>"
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then the answer is 403
    And the "writer" service was asked nothing

    Examples:
      | who            | roles       |
      | reader@x.org   | release     |
      | stranger@x.org | opportunity |

  Scenario: A save from another site is refused
    Given requests come from "https://evil.example"
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then the answer is 403
    And the "writer" service was asked nothing

  Scenario: A save from no site is refused
    Given requests come from nowhere
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then the answer is 403
    And the "writer" service was asked nothing

  Scenario: An owner with no writer can't save
    Given the owner has no writer
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then the answer is 403
    And the "writer" service was asked nothing

  Scenario: A site that can't save refuses a save
    Given the site can't save
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then the answer is 403
    And the "writer" service was asked nothing

  Scenario: A save to another page is not found
    When I POST to "/other" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then the answer is 404
    And the "writer" service was asked nothing

  Scenario: A form without a note says why, and saves nothing
    When I POST to "/state" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
    Then the answer is 400
    And the answer includes "needs a note"
    And the "writer" service was asked nothing

  Scenario: A blank note says why, and saves nothing
    When I POST to "/state" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note |     |
    Then the answer is 400
    And the answer includes "needs a note"
    And the "writer" service was asked nothing

  Scenario: A note too long says why, and saves nothing
    When I POST to "/state" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx |
    Then the answer is 400
    And the answer includes "at most 200"
    And the "writer" service was asked nothing

  Scenario: A form not read from the state says why, and saves nothing
    When I POST to "/state" with the form:
      | note | n |
    Then the answer is 400
    And the answer includes "Reload the page"
    And the "writer" service was asked nothing

  Scenario: A form read from something else says why, and saves nothing
    When I POST to "/state" with the form:
      | base | nope |
      | note | n |
    Then the answer is 400
    And the answer includes "Reload the page"
    And the "writer" service was asked nothing

  Scenario: A repository the app can't see says why, and saves nothing
    When I POST to "/state" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | n |
      | repo | stranger |
    Then the answer is 400
    And the answer includes "isn&#39;t a repository"
    And the "writer" service was asked nothing

  Scenario: A project that isn't one of the labels says why, and saves nothing
    When I POST to "/state" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | n |
      | repo | good |
      | good.project | typo |
    Then the answer is 400
    And the answer includes "isn&#39;t one of the labels"
    And the "writer" service was asked nothing

  Scenario: A new label not given says why, and saves nothing
    When I POST to "/state" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | n |
      | repo | good |
      | good.project | __new__ |
    Then the answer is 400
    And the answer includes "none is given"
    And the "writer" service was asked nothing

  Scenario: A label not in lower case says why, and saves nothing
    When I POST to "/state" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | n |
      | new-label | Bad Label |
      | repo | good |
      | good.project | __new__ |
    Then the answer is 400
    And the answer includes "A label is lower case"
    And the "writer" service was asked nothing

  Scenario: A new label no repository takes says why, and saves nothing
    When I POST to "/state" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | n |
      | new-label | spare |
      | repo | good |
      | good.project | tools |
    Then the answer is 400
    And the answer includes "wouldn&#39;t be kept"
    And the "writer" service was asked nothing

  Scenario: A form too large is refused
    When I POST a form of 300 KB to "/state"
    Then the form is refused, by a 400 or by closing the connection
    And the "writer" service was asked nothing

  Scenario: A failure saving is said, not thrown
    Given the "writer" service answers "POST /save" with 500 and:
      """
      GitHub said 500
      """
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then the answer is 502
    And the answer includes "GitHub said 500"

  Scenario: A save reads the state afresh
    Given the "writer" service answers "POST /save" with 200 and:
      """
      {"status": "opened", "url": "https://github.com/x/pull/1", "autoMerge": "on"}
      """
    And I have looked at "/state"
    When I POST to "/state" with the form:
      | base          | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note          | Govern good |
      | repo          | good |
      | good.board    | on |
      | good.protect  | on |
      | good.govern   | on |
      | good.project  | tools |
      | repo          | bad |
      | bad.board     | on |
      | bad.protect   | on |
    Then "the state file" was tried 2 times

  Scenario: After a save the state isn't the old one
    Given the "writer" service answers "POST /save" with 200 and:
      """
      {"status": "opened", "url": "https://github.com/x/pull/1", "autoMerge": "on"}
      """
    And I have looked at "/state"
    And I have saved a change to the state
    When I GET "/state"
    Then "the state file" was tried 3 times

  Scenario: History offers going back to any but the newest
    When I GET "/history"
    Then the answer includes "/state/revert/cccccccccccccccccccccccccccccccccccccccc"
    And the answer does not include "/revert/dddddddddddddddddddddddddddddddddddddddd"

  Scenario: History offers a reader no going back
    Given I am signed in as "reader@x.org"
    And my access token is "release"
    When I GET "/history"
    Then the answer does not include "revert"

  Scenario: Reverting saves the old file
    Given the "writer" service answers "POST /save" with 200 and:
      """
      {"status": "opened", "url": "https://github.com/x/pull/1", "autoMerge": "on"}
      """
    When I POST to "/state/revert/cccccccccccccccccccccccccccccccccccccccc" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | Undo it |
    Then the answer is 200
    And the "writer" service was sent:
      """
      {"owner": "example-org", "sha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "note": "Undo it", "who": "op@x.org",
       "state": {"owner": "example-org", "repos": {"good": {"board": true, "protect": true, "govern": false}}}}
      """

  Scenario: The state page offers the labels in use, the current one chosen, and a new one
    When I GET "/state"
    Then the answer includes "<select name=\"good.project\" aria-label=\"good project\"><option value=\"\">None</option><option value=\"tools\" selected>tools</option><option value=\"__new__\">New label…"
    And the answer includes "<select name=\"bad.project\" aria-label=\"bad project\"><option value=\"\" selected>None"
    And the answer includes "<select name=\"unlisted.project\""
    And the answer includes "name=\"new-label\""

  Scenario: A new label goes to each repository set to it
    Given the form:
      | new-label    | shiny   |
      | repo         | good    |
      | good.board   | on      |
      | good.project | __new__ |
      | repo         | bad     |
      | bad.board    | on      |
      | bad.project  | __new__ |
    When the state is made from the form
    Then the result's "repos.good.project" is "shiny"
    And the result's "repos.bad.project" is "shiny"

  Scenario: A new label, once given, is one of the labels
    Given the form:
      | new-label    | shiny   |
      | repo         | good    |
      | good.board   | on      |
      | good.project | __new__ |
      | repo         | bad     |
      | bad.board    | on      |
      | bad.project  | __new__ |
    When the labels of the state made from the form are listed
    Then the result is:
      """
      ["shiny"]
      """

  Scenario: The labels are those in use
    When the labels of the state are listed
    Then the result is:
      """
      ["tools"]
      """

  Scenario: stateFrom keeps what the form doesn't name, adds on a role, and drops a project
    Given the form:
      | new-label    | pub     |
      | repo         | good    |
      | good.board   | on      |
      | repo         | unlisted |
      | repo         | more    |
      | more.govern  | on      |
      | more.project | __new__ |
    When the state is made from the form, with "good,bad,unlisted,more" visible
    Then the result is:
      """
      {"owner": "example-org", "repos": {
        "bad": {"board": true, "protect": true, "govern": false},
        "good": {"board": true, "protect": false, "govern": false},
        "more": {"project": "pub", "board": false, "protect": false, "govern": true}}}
      """

  Scenario: A repository in the state stays even with every role off
    Given the form:
      | repo | good |
    When the state is made from the form
    Then the result's "repos.good" is "{\"board\": false, \"protect\": false, \"govern\": false}"

  Scenario: A form without a note throws FormError
    Given an empty form
    When the note is read from the form
    Then the refusal is a FormError

  Scenario: A form with a bad sha throws FormError
    Given the form:
      | base | zz |
    When the sha is read from the form
    Then the refusal is a FormError

  Scenario: A note is one line
    Given the form:
      | note | a\nb |
    When the note is read from the form
    Then the result is "a b"

  Scenario: The file keeps the state's order and every key, indented, ending in a newline
    Given the state:
      """
      {"owner": "o", "repos": {"b": {"board": true, "deploy": true}, "a": {"board": false}}, "note": "kept"}
      """
    When the state's file is written
    Then the result is:
      """
      {
        "owner": "o",
        "repos": {
          "b": {
            "board": true,
            "deploy": true
          },
          "a": {
            "board": false
          }
        },
        "note": "kept"
      }

      """

  Scenario: The writer opens a pull request on the state repository
    Given the GitHub repository "example-org/release-state" holds:
      """
      {"state.json": "{\"owner\": \"example-org\", \"repos\": {}}\n", "README.md": "Which repositories are on the board\n"}
      """
    And the time is "2026-10-30T10:00:00Z"
    And GitHub gives an installation's token until "2026-10-30T11:00:00Z"
    And the reader app
    And the reader has read the state file
    And the state writer app, its branches ending in "0a1b2c"
    When the writer saves the state "{\"good\": {\"board\": true, \"protect\": true, \"govern\": false, \"project\": \"tools\"}}" over the one read, noting "Why", for "op@x.org"
    Then the result's "status" is "opened"
    And the result's "url" is "https://github.com/example-org/release-state/pull/1"
    And the result's "branch" is "state/20261030100000-0a1b2c"

  Scenario: The writer's proposal changes one file, on what was read, saying why and for whom
    Given the GitHub repository "example-org/release-state" holds:
      """
      {"state.json": "{\"owner\": \"example-org\", \"repos\": {}}\n", "README.md": "Which repositories are on the board\n"}
      """
    And the time is "2026-10-30T10:00:00Z"
    And GitHub gives an installation's token until "2026-10-30T11:00:00Z"
    And the reader app
    And the reader has read the state file
    And the state writer app, its branches ending in "0a1b2c"
    When the writer saves the state "{\"good\": {\"board\": true, \"protect\": true, \"govern\": false, \"project\": \"tools\"}}" over the one read, noting "Why", for "op@x.org"
    And what GitHub holds of the save is read
    Then the result is:
      """
      {"pulls": [{"title": "Why", "body": "Requested by op@x.org in the release control plane.", "head": "state/20261030100000-0a1b2c", "base": "main"}],
       "parents": ["start"],
       "message": ["Why", "", "Requested-by: op@x.org"],
       "files": ["README.md", "state.json"],
       "state": ["{", "  \"owner\": \"example-org\",", "  \"repos\": {", "    \"good\": {", "      \"board\": true,", "      \"protect\": true,", "      \"govern\": false,", "      \"project\": \"tools\"", "    }", "  }", "}", ""]}
      """

  Scenario: The writer asks GitHub to merge its pull request by itself
    Given the GitHub repository "example-org/release-state" holds:
      """
      {"state.json": "{\"owner\": \"example-org\", \"repos\": {}}\n", "README.md": "Which repositories are on the board\n"}
      """
    And the time is "2026-10-30T10:00:00Z"
    And GitHub gives an installation's token until "2026-10-30T11:00:00Z"
    And the "github.edit-pr" integration answers "POST /graphql" with 200 and:
      """
      {"data": {"enablePullRequestAutoMerge": {"clientMutationId": null}}}
      """
    And the reader app
    And the reader has read the state file
    And the state writer app, its branches ending in "0a1b2c"
    When the writer saves the state "{\"good\": {\"board\": true, \"protect\": true, \"govern\": false, \"project\": \"tools\"}}" over the one read, noting "Why", for "op@x.org"
    Then the result's "autoMerge" is "on"

  Scenario: The writer calls GitHub as its own installation, Contents and pull requests write only
    Given the GitHub repository "example-org/release-state" holds:
      """
      {"state.json": "{\"owner\": \"example-org\", \"repos\": {}}\n", "README.md": "Which repositories are on the board\n"}
      """
    And the time is "2026-10-30T10:00:00Z"
    And GitHub gives an installation's token until "2026-10-30T11:00:00Z"
    And the "github.edit-pr" integration answers "POST /graphql" with 200 and:
      """
      {"data": {"enablePullRequestAutoMerge": {"clientMutationId": null}}}
      """
    And the reader app
    And the reader has read the state file
    And the state writer app, its branches ending in "0a1b2c"
    When the writer saves the state "{\"good\": {\"board\": true, \"protect\": true, \"govern\": false, \"project\": \"tools\"}}" over the one read, noting "Why", for "op@x.org"
    And what was asked of GitHub is listed
    Then the result is:
      """
      [{"request": "POST /app/installations/11/access_tokens", "by": "the app", "sent": {"permissions": {"contents": "read"}}},
       {"request": "GET /repos/example-org/release-state/contents/state.json?ref=main", "by": "the installation"},
       {"request": "POST /app/installations/11/access_tokens", "by": "the app", "sent": {"permissions": {"contents": "write", "pull_requests": "write"}}},
       {"request": "GET /repos/example-org/release-state/git/ref/heads/main", "by": "the installation"},
       {"request": "GET /repos/example-org/release-state/git/commits/start", "by": "the installation"},
       {"request": "GET /repos/example-org/release-state/contents/state.json?ref=start", "by": "the installation"},
       {"request": "POST /repos/example-org/release-state/git/trees", "by": "the installation"},
       {"request": "POST /repos/example-org/release-state/git/commits", "by": "the installation"},
       {"request": "POST /repos/example-org/release-state/git/refs", "by": "the installation"},
       {"request": "POST /repos/example-org/release-state/pulls", "by": "the installation"},
       {"request": "POST /graphql", "by": "the installation"}]
      """

  Scenario: The writer saving the state the repository holds already writes nothing to GitHub
    Given the GitHub repository "example-org/release-state" holds:
      """
      {"state.json": "{\n  \"owner\": \"example-org\",\n  \"repos\": {\n    \"good\": {\n      \"board\": true,\n      \"protect\": true,\n      \"govern\": false,\n      \"project\": \"tools\"\n    }\n  }\n}\n", "README.md": "Which repositories are on the board\n"}
      """
    And the time is "2026-10-30T10:00:00Z"
    And GitHub gives an installation's token until "2026-10-30T11:00:00Z"
    And the reader app
    And the reader has read the state file
    And the state writer app, its branches ending in "0a1b2c"
    When the writer saves the state "{\"good\": {\"board\": true, \"protect\": true, \"govern\": false, \"project\": \"tools\"}}" over the one read, noting "Why", for "op@x.org"
    Then the result is:
      """
      {"status": "nothing to change"}
      """
    And the "github.edit-pr" integration wrote nothing

  Scenario: The writer saves nothing over a state someone changed since it was read
    Given the GitHub repository "example-org/release-state" holds:
      """
      {"state.json": "{\"owner\": \"example-org\", \"repos\": {}}\n", "README.md": "Which repositories are on the board\n"}
      """
    And the time is "2026-10-30T10:00:00Z"
    And GitHub gives an installation's token until "2026-10-30T11:00:00Z"
    And the reader app
    And the reader has read the state file
    And the state writer app, its branches ending in "0a1b2c"
    And someone else pushes to "main" of "example-org/release-state":
      """
      {"state.json": "{\"owner\": \"example-org\", \"repos\": {\"theirs\": {}}}\n"}
      """
    When the writer saves the state "{\"good\": {\"board\": true, \"protect\": true, \"govern\": false, \"project\": \"tools\"}}" over the one read, noting "Why", for "op@x.org"
    Then the result is:
      """
      {"status": "stale", "path": "state.json"}
      """

  Scenario: A save's branch says when it is, and has a part of its own
    When a branch is named at "2026-10-30T10:00:00Z"
    Then the result has 27 characters
    And the result matches "state/20261030100000-*"

  Scenario: The reader reads the file with its sha
    Given the GitHub repository "example-org/release-state" holds:
      """
      {"state.json": "{\"owner\": \"example-org\", \"repos\": {\"good\": {\"board\": true, \"protect\": true, \"govern\": true, \"project\": \"tools\"}, \"bad\": {\"board\": true, \"protect\": false, \"govern\": false}}}\n"}
      """
    And the reader app
    When the reader reads the state file, and whose blob its sha is
    Then the result's "state.owner" is "example-org"
    And the result's "state.repos.good" is "{\"board\": true, \"protect\": true, \"govern\": true, \"project\": \"tools\"}"
    And the result's "state.repos.bad" is "{\"board\": true, \"protect\": false, \"govern\": false}"
    And the result's "sha" is "state.json"

  Scenario: The reader lists every page of repositories
    Given the time is "2026-10-30T10:00:00Z"
    And GitHub gives an installation's token until "2026-10-30T11:00:00Z"
    And GitHub lists 101 repositories to the installation, the last named "last"
    And the reader app
    When the reader lists the repositories
    Then the result has 101 names
    And the result includes "last"

  Scenario: The reader asks for each page once, as the installation
    Given the time is "2026-10-30T10:00:00Z"
    And GitHub gives an installation's token until "2026-10-30T11:00:00Z"
    And GitHub lists 101 repositories to the installation, the last named "last"
    And the reader app
    When the reader lists the repositories
    And what was asked of GitHub is listed
    Then the result is:
      """
      [{"request": "POST /app/installations/11/access_tokens", "by": "the app", "sent": {"permissions": {"contents": "read"}}},
       {"request": "GET /installation/repositories?per_page=100&page=1", "by": "the installation"},
       {"request": "GET /installation/repositories?per_page=100&page=2", "by": "the installation"}]
      """

  Scenario: The config takes a writer installation
    Given the settings:
      | RELEASE_OWNER                        | a |
      | RELEASE_READER_APP_INSTALLATION_ID   | 1 |
      | RELEASE_STATE_WRITER_INSTALLATION_ID | 2 |
      | OIDC_CLIENT_ID                       | c |
      | OIDC_CLIENT_SECRET                   | s |
      | RELEASE_READER_APP_ID                | 9 |
      | RELEASE_READER_APP_KEY               | k |
      | STORAGE_TOKEN_FILE                   | f |
      | RELEASE_STATE_WRITER_APP_ID          | 8 |
      | RELEASE_STATE_WRITER_APP_KEY         | w |
    When the config is read
    Then the result's "owner.writerInstallation" is "2"
    And the result's "writerId" is "8"

  Scenario: The config needs no writer installation
    Given the settings:
      | RELEASE_OWNER                        | a |
      | RELEASE_READER_APP_INSTALLATION_ID   | 1 |
      | RELEASE_STATE_WRITER_INSTALLATION_ID | 2 |
      | OIDC_CLIENT_ID                       | c |
      | OIDC_CLIENT_SECRET                   | s |
      | RELEASE_READER_APP_ID                | 9 |
      | RELEASE_READER_APP_KEY               | k |
      | STORAGE_TOKEN_FILE                   | f |
      | RELEASE_STATE_WRITER_APP_ID          | 8 |
      | RELEASE_STATE_WRITER_APP_KEY         | w |
    And the setting "RELEASE_STATE_WRITER_INSTALLATION_ID" is not set
    When the config is read
    Then the result's "owner.writerInstallation" is "null"

  Scenario: The config's writer installation is a number
    Given the settings:
      | RELEASE_OWNER                        | a |
      | RELEASE_READER_APP_INSTALLATION_ID   | 1 |
      | RELEASE_STATE_WRITER_INSTALLATION_ID | x |
      | OIDC_CLIENT_ID                       | c |
      | OIDC_CLIENT_SECRET                   | s |
      | RELEASE_READER_APP_ID                | 9 |
      | RELEASE_READER_APP_KEY               | k |
      | STORAGE_TOKEN_FILE                   | f |
      | RELEASE_STATE_WRITER_APP_ID          | 8 |
      | RELEASE_STATE_WRITER_APP_KEY         | w |
    When the config is read
    Then it is refused, saying "must be a number"

  Scenario: An operator sees what fixes secret scanning: a button, or the next apply
    Given the board shows push protection off for good and bad
    And the state protects good, but not bad
    When I GET "/"
    Then the answer includes "action=\"/state/turn-on\"" once
    And the answer includes "name=\"repo\" value=\"bad\""
    And the answer includes "Protect is on, so the next apply turns these on"

  Scenario: A reader sees the notch, and no way to fix it
    Given the board shows push protection off for good and bad
    And the state protects good, but not bad
    And I am signed in as "reader@x.org"
    And my access token is "release"
    When I GET "/"
    Then the answer includes "push protection off"
    And the answer does not include "turn-on"
    And the answer does not include "next apply"

  Scenario: Nothing to fix shows no button
    Given the board shows bad's secret scanning settings as not available
    And the state protects good, but not bad
    When I GET "/"
    Then the answer does not include "turn-on"
    And the answer does not include "next apply"

  Scenario: Turn on saves that repository's protect, and nothing else
    Given the "writer" service answers "POST /save" with 200 and:
      """
      {"status": "opened", "url": "https://github.com/x/pull/1", "autoMerge": "on"}
      """
    And the state protects good, but not bad
    When I POST to "/state/turn-on" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | Turn on |
      | repo | bad |
    Then the answer is 200
    And the "writer" service was sent:
      """
      {"owner": "example-org", "sha": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "note": "Turn on", "who": "op@x.org",
       "state": {"owner": "example-org", "repos": {
         "good": {"board": true, "protect": true, "govern": false, "project": "tools"},
         "bad": {"board": true, "protect": true, "govern": false}}}}
      """

  Scenario Outline: Turn on refuses a repository not in the state
    Given the state protects good, but not bad
    When I POST to "/state/turn-on" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | Turn on |
      | repo | <repo> |
    Then the answer is 400
    And the "writer" service was asked nothing

    Examples:
      | repo      |
      | unlisted  |
      | __proto__ |

  Scenario: Turn on refuses a reader
    Given the state protects good, but not bad
    And I am signed in as "reader@x.org"
    And my access token is "release"
    When I POST to "/state/turn-on" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | Turn on |
      | repo | bad |
    Then the answer is 403
    And the "writer" service was asked nothing

  Scenario: Turn on refuses another site
    Given the state protects good, but not bad
    And requests come from "https://evil.example"
    When I POST to "/state/turn-on" with the form:
      | base | aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa |
      | note | Turn on |
      | repo | bad |
    Then the answer is 403
    And the "writer" service was asked nothing
