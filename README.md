# release-controlplane

The software that runs the release control plane. The roles of each repository
live in the state repository, `Sustenaut/release-state`; board snapshots live in storage.
`k8s-schryer/` deploys the same app for schryer, whose own board, state and apps are in
`schryer/release-controlplane` and `schryer/release-state`. See the
[design](https://claude.ai/artifact/KGAd5vKckHCWbrKQCKMhSV).

## The app

`app/` is a small Node server with no build step, for the team to read: one owner's board, its state, and the history of both. Its pages are plain HTML with no scripts.

A repository's project is a label that groups it on the board. An operator picks it
from a list of the labels in use, or adds one with "New label". It changes nothing
else.

An operator changes the state on the state page, or goes back to an earlier one on
the history page. Where the board says secret scanning or push protection is off, its
security breakdown offers a "Turn on" button if the repository's protect is off, and
otherwise says the next apply will do it. Nothing here turns them off. Each change needs a note, and becomes a pull request on the
state repository that merges itself once `state / valid` passes, naming who asked. If
the state has changed since the page was loaded, nothing is saved and it says to look
again.

It trusts the email and access token oauth2-proxy puts in `X-Forwarded-Email` and
`X-Forwarded-Access-Token`, so nothing but the proxy may reach it.

Who may use it is kept on auth's [access page](https://auth.sustenaut.eu/realms/team/access):
the `release` role may read, and a `controller` may change the state as well. On each
request the app compares auth's hash of that list, kept 2 seconds, and asks for the
person's roles again if it changed or after 5 minutes, so a role taken away counts at
their next request. With no requests it asks nothing. If auth can't be reached, people
it already vouched for keep reading, and changes are refused. **A deployment is for one owner.** Another owner
runs its own, from the same image, with its own settings, sign-in, secrets and storage
tenant, so neither can see the other.

| Setting | What |
|---|---|
| `RELEASE_OWNER` | The GitHub owner this deployment is for. Its state repository is `<owner>/release-state`, and its storage tenant `release-<owner>`. |
| `RELEASE_READER_APP_INSTALLATION_ID` | The reader app's installation on that owner |
| `RELEASE_READER_APP_ID`, `RELEASE_READER_APP_KEY` | The reader app, which reads `<owner>/release-state` |
| `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET` | The sign-in client, which alone may read its hash of the access list |
| `ALLOWED_EMAILS` | Instead of those, for a realm with no access page: the addresses that may read and change the state, separated by commas |
| `STORAGE_TOKEN_FILE` | The pod's projected token for storage, read on each request |
| `RELEASE_STATE_WRITER_APP_ID`, `RELEASE_STATE_WRITER_APP_KEY`, `RELEASE_STATE_WRITER_INSTALLATION_ID` | The state writer app, which may write only to the state repository. Without them, the app only reads. |
| `RELEASE_BOARD_WORKFLOW` | Optional: `owner/repository/file` of the public workflow that makes the board, for the board's "Last checked" |
| `AUTH_REALM_URL`, `STORAGE_URL`, `PORT` | Optional: `https://auth.sustenaut.eu/realms/team`, `https://storage.sustenaut.eu` and `8080` |

## What runs

- **`hourly-board.yml`**, each hour: reads Sustenaut's `state.json` with the
  reader app, grades what it puts on the board with `pubfleet board`, and keeps
  `board.json` in the storage tenant `release-<owner>` if a fact or a grade changed
  (`pubfleet board-publish`), moving the `board` head. This repository is public
  and a state file may name private repositories, so this workflow's logs print no
  repository's name and it uploads no artifact.
- **`fleet-nightly.yml`**, each night: pubfleet's reusable nightly on
  what its `state.json` governs. It has no `schedule:`: the convergence engine dispatches it
  at the times release-state's `fleet-runs.json` gives, a person may Run now from the
  engine's `/fleet-runs`, and observability's `fleet_run_silent` and `fleet_run_unstarted`
  say when a time goes unstarted. It needs the nightly app's `NIGHTLY_APP_CLIENT_ID` variable
  and `NIGHTLY_APP_KEY` secret, and the secrets `SUSTENAUT_SLACK_BOT_TOKEN` and
  `SLACK_DM_USER_ID`, here. Its `plan` job also reads release-state's `floors.json`, the
  fleet's advisory floors, as the reader app, and hands it to the nightly's `floors` input,
  so the nightly's security pass raises each copy an advisory affects before the bumps run;
  with no `floors.json` there the input is empty and the nightly runs no security pass.
  It hands over release-state's `healing.json` the same way, the rules by which the nightly
  repairs what holds a copy below its floor; when that can't be read, the night goes on, says
  so, and only reports.
  Its `advisories` job (passes `all` or `advisories`) runs `bin/floors-advisories`: the
  lock files of every governed repository, checked out as r1, r2 ..., asked about through
  `pubfleet floors --advisories`, then `--propose` and `--expired --write` on a copy of
  `floors.json`, as one pull request on release-state's `pubfleet-floors` branch that a
  person merges (closed on a night that changes nothing). Only GitHub-reviewed GHSA,
  RustSec and PyPA advisories with a fixed version propose a floor; the rest are alerts in
  the pull request and warnings in the run. Expiry is skipped while any repository can't be
  cloned, and a repository whose tree holds locks but whose checkout gave none fails the
  job. A green pull
  request is merged without a person where release-state's `state.json` says `"queue": true`,
  or where the repository releases a package and deploys nothing. The `message` job ends the
  run with one Slack message to the operator (`bin/nightly-message`): what pubfleet's nightly
  merged, left and failed, any job here that failed, release-state's floors and discover pull
  requests that wait for a person, and what `pubfleet variables --check` finds when a
  repository's GitHub variables aren't what the state gives them, as after a change by hand.
  It puts nothing back, and the log says only whether they differ.
  Its `pubrules` job runs `bin/pubrules-facts` on `state.json`, as the reader app: for each
  repository on the board, two facts every night, passes as well as failures, its pubrules
  pin against pubrules' latest release and main's `pubrules sync --check`, with the pinned and
  latest versions, main's commit and run, and what to run to fix it. They go to storage's
  private `pubrules-checks` buffer, as the job's OpenID Connect token; the integrations ingest
  loads them into BigQuery's `platform.pubrules_checks`, observability's `pubrules_drift` rule
  opens a signal per failing check, and the notifier posts it with its fix. The deploy
  block declares the tenant and integrations' `INGEST_PUBRULES_CHECKS`. Its log and summary
  give only counts.
- **`security-floors.yml`**, each hour: asks OSV about every version a governed repository
  locks, with the nightly's script (`bin/floors-advisories --add-only`), and adds or raises
  floors in release-state's `floors.json` for GitHub-reviewed GHSA, RustSec and PyPA advisories
  whose fix is at least 6 hours old. It never takes a floor out. The change is a pull request
  on release-state's `pubfleet-floors-now` branch (`bin/floors-pull`, which writes nothing when
  `floors.json` changed on main while OSV was asked), which `bin/floors-merge` merges by itself
  once `state / valid` is green (David, 2026-12-27), and only while it is this run's one commit
  to `floors.json` alone: that repository also holds who has access and every repository's
  rules. The merge starts `fleet-nightly.yml` with `passes: security` (release-state's
  `fleet-runs.json`, `when.changed`), which first waits, 45 minutes at most, while the engine
  is cutting a release wave (`bin/wait-for-wave`), and says nothing in Slack when it changed
  nothing. The convergence engine starts the hourly run too. It has a concurrency group of its
  own, and sends one Slack message for the first hour that fails.
- **`release-wave.yml`**, the night's releases in waves: pubrules' reusable
  `release-wave.yml`, pinned to a pubrules release tag (the engine takes its tokens only from
  that workflow at a tag, called from here on main). A person starts it by hand for now; the
  convergence engine is to start it with a `repository_dispatch` of type `release-wave`, which
  it doesn't send yet. Its `repos` job reads
  `state.json` as the reader app and keeps the governed repositories that are public and
  have a `release.json` on main; a private one is dropped before anything prints its name,
  and with none left the wave doesn't run. Each run plans one wave with this repository's
  locked `pubfleet waves --next`, posts it to the engine, and waits in the environment
  `release-wave`, which only the team package-release-squad approves: one approval releases
  the whole wave, each package signed with the approver's key. The next wave is a new run,
  after the nightly's bump has moved the pins to this wave's tags. Its input `package` releases
  one package alone, with the versions its own lock names, and looks at its repository only; the
  plan refuses one that is not due.
- **`whole-wave.yml`**, everything that is due on one approval: pubrules' reusable
  `whole-wave.yml`, pinned to a release tag like the other. The convergence engine starts it
  with a wave's id and the SHA-256 of its list when a person presses Start in the console. The
  run waits once in the environment `release-wave`, then releases tier after tier. The two wave
  workflows never run at the same time.
- **`wave-update.yml`**, between two tiers of such a wave: pubfleet's reusable `wave-update.yml`,
  pinned to a release tag too, moves the packages that waited to the versions just released, each by
  one pull request merged once its checks pass. The engine starts it, checks every merge itself, and
  waits for it 90 minutes at most. The approval of the wave covers it.

## Its calls

The app reads storage (the board and its log) with integrations' generated storage
client, and from GitHub as `github.board-read` the board workflow's last run and, in one
search kept for a minute, the nightly app's open pull requests (from `pubrules-nightly`
or `pubrules-security`), which the board's Version column links in place of the release;
that search uses a reader token of its own, for Pull requests read only. All go through
one `Caller` from [integrations](https://github.com/Sustenaut/integrations)
(`@sustenaut/integrations`, pinned to a release tag in `package.json`): each call has its
class's timeout and retries and leaves a record. The records go to the call log
(`app/calls.js`): every two minutes an Avro file, written with the pod's storage token
into the buffer `calls-release-controlplane`, which integrations' ingest loads into the
BigQuery dataset `calls_release_controlplane`. With `CALL_LOG_METRIC_SECONDS`, which
`pubfleet variables` sets from the state's SLA block (its default is `null`: none), each
deployment also writes its heartbeat metric to Cloud Monitoring, as `sustenaut-heartbeat`
with no key. With `CALL_LOG_DEADLINE_SECONDS`, also from the SLA block (30 for tight), its
call log file goes only once a call has waited that long, not every two minutes, since
the heartbeat says the app is alive. Both Deployments are `app`, so schryer's sets
`CALL_LOG_SENDER=schryer`: its pods write the call log and the heartbeat as the sender
`schryer`, each pod keeping its own suffix, and release-state's SLA block alerts on its
silence apart from Sustenaut's `app`.
pubpr makes its own calls to GitHub.

## Its tests

`make functional` runs the app's scenarios (cucumber-js, `app/test`) and the scripts'
(pytest-bdd, `tests`). What the app asks GitHub replays recordings: pubtest's cassettes, in
the private `release-controlplane-data` beside this checkout, without which the app's
scenarios don't start. This records them, against repositories made for it in the GitHub
test org:

```sh
./with-secrets node_modules/.bin/pubtest record --all
```

## The reader app's values

This repository's `pubrules.json` names the reader app's three values in Bitwarden
and on GitHub, in its `github_app` block. `pubsec app-secrets` sends them here:

```sh
./with-secrets ./pubsec app-secrets --check   # checks only, sends nothing
./with-secrets ./pubsec app-secrets
```

`./with-secrets` reads the `Sustenaut` Bitwarden Secrets Manager project. It needs
that project's read-only machine token, as `BWS_ACCESS_TOKEN` or a line in this
checkout's gitignored `.env`.

## Deploying

On each merge to main, `.github/workflows/image.yml` builds the image while CI runs. Once CI
has passed, `deploy.yml` takes it and applies `k8s/` to namespace `release` with pubrules' `k8s-deploy.yml`, once
`DEPLOY_RELEASE` is `on`, and `k8s-schryer/` to `release-schryer`, once `DEPLOY_SCHRYER`
is `on`.

To go back to a version that ran before, start `deploy.yml` by hand with `commit`, all 40
characters of it. Its image is kept, so nothing is built. The versions there are to go back
to are the [deployments](https://github.com/Sustenaut/release-controlplane/deployments/main) that succeeded. Both units go back together. From
then on merges are not deployed, until someone starts `deploy.yml` with `end_hold`.

pubrules.json's `deploy` block lists everything else the two deployments need: its top
level is the unit `release` (release.sustenaut.eu), and `units` adds `release-schryer`
(release.schryer.eu). pubrules' deploy walk checks each need and makes what it can. To
take Sustenaut's deployment live, or bring it back in step, from a checkout of this
repository with Sustenaut/shared-infra and Sustenaut/auth checked out beside it, on a
machine on the admin tailnet, signed in to `gh`:

```sh
./with-secrets ./pubdeploy walk --fulfil --unit release --server sustenaut --zones ../shared-infra/pubrules.json
```

schryer.eu's zone is kept in schryer/schryer-eu-infra, so schryer's unit is walked with
that checkout beside this one:

```sh
./with-secrets ./pubdeploy walk --unit release-schryer --server sustenaut --zones ../schryer-eu-infra/pubrules.json
```

It checks every need, prints the plan, and waits for a typed `yes`; then it makes each
missing need it can, over the admin channel (`ssh root@sustenaut`), and checks it again.
Every run can run again: what is ready is left alone. For the unit `release`, in order:

| Need | What the walk does |
|---|---|
| the namespace `release` | the server's `sustenaut-app`, which makes it and its deploy identity |
| `bitwarden.generated` `release-cookie-secret` | oauth2-proxy's cookie secret: a new one of its shape, written to Bitwarden, when it is missing or misshapen |
| the Secret `release-secrets` | made from the reader and state writer apps' six values in Bitwarden (`github-release-reader-id`, `-key`, `-installation-id` and `github-release-writer-id`, `-key`, `-installation-id`) and the cookie secret; the app and oauth2-proxy restarted |
| `auth.sign-in-client` | sustenaut.eu's team-site client in the team realm, role `release`: the approval record written into shared-infra's `infra/auth-approvals.json` when auth.sustenaut.eu wants one, and once the client is issued, the Secret `release-oidc` made from it on the server |
| `gcp.workload-identity` `app` | that the app's ServiceAccount may act as `sustenaut-heartbeat`, which writes the heartbeat metric; a missing grant is proposed (shared-infra's `infra/services-identity.tf`); `release-schryer` has the same need for its own ServiceAccount |
| `k8s.manifests` | `k8s/admin/network-policy.yaml` applied: only oauth2-proxy's pods may reach the app |
| the repository's secrets and variables | the reader and nightly apps' values and the Slack secrets, from Bitwarden, as `pubsec app-secrets` sends them |
| `DEPLOY_RELEASE` and the rollout | the gate on, once everything before it is ready, and `deploy.yml` run and waited for |
| `service.health` | `https://release.sustenaut.eu/healthz` answers |

A new cookie secret wants a Bitwarden token that may write: the walk asks for it once, at
a hidden prompt, and keeps it only in its process. An approval record is a change to
shared-infra: commit it there, merge, apply, and run the walk again.

Some needs it only checks, and says what a person does:

- **The six app values in Bitwarden**: made when the apps are (each app's own steps).
- **storage's tenants** in Sustenaut/storage's `tenants.json`: `release-sustenaut`
  (the board, which `k8s:release/app` and the engine, `k8s:convergence/app`, read and this
  repository's main writes) and
  `calls-release-controlplane` (the call log buffer, which both deployments' apps
  write). When one is missing, the fix is the entry to add there.
- **Its entry in another service's variables**: `release-controlplane` in integrations'
  `INGEST_DATASETS`. Its senders `release_controlplane/app` and `release_controlplane/schryer` are in release-state's SLA block, whose tier `pubfleet variables` sets in
  observability's `OBSERVABILITY_SENDERS`, so no need here checks it.
- **The DNS record** for `release.sustenaut.eu`, in shared-infra's hosting block.
- **storage itself** (`upstream`).

The unit `release-schryer` is schryer's: its values are in schryer's own Bitwarden
project and its sign-in client is kept on the photos server, so
schryer/release-controlplane's `push-secrets.sh` and `register-client.sh` put in its
Secrets `release-secrets` and `release-oidc` and its network policy. This repository's
walk only checks that they are there with the keys the manifests read, along with
storage's tenant `release-schryer`, its heartbeat's workload identity, the shared needs
above, and `DEPLOY_SCHRYER`.

`./pubdeploy walk` without `--fulfil` (or `pubdeploy check`) changes nothing, and
`./pubdeploy walk --offline` checks only the files. `.github/workflows/deploy-check.yml`
walks both units every 30 minutes, read-only, with the deploy key, and writes the walk to
storage's `plane` tenant; it fails when a need is missing, drift or blocked.
