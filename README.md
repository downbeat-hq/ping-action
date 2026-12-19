# Downbeat ping

Report a GitHub Actions job to a [Downbeat](https://downbeat.sh) check. If a
scheduled workflow fails, is cancelled, runs too long or stops running at all,
Downbeat alerts you by email, Slack, Telegram, ntfy, Pushover or webhook.

Each ping carries a link back to the workflow run, so the alert takes you
straight to the logs.

## Use

1. In Downbeat, create a check with the workflow's schedule (the same cron
   expression, in UTC). Scheduled workflows often start late, so give it a
   grace period of 30 minutes or more.
2. Copy the check's ping address and save it as a repository secret named
   `DOWNBEAT_PING_URL` (Settings, Secrets and variables, Actions).
3. Add a ping at the start of the job and one at the end that always runs:

```yaml
on:
  schedule:
    - cron: '0 3 * * *'

jobs:
  nightly:
    runs-on: ubuntu-latest
    steps:
      - uses: downbeat-hq/ping-action@v1
        with:
          ping-url: ${{ secrets.DOWNBEAT_PING_URL }}
          status: start

      # ... your steps ...

      - if: always()
        uses: downbeat-hq/ping-action@v1
        with:
          ping-url: ${{ secrets.DOWNBEAT_PING_URL }}
          status: ${{ job.status }}
```

The start ping lets Downbeat measure how long each run takes and alert when
one runs past the check's maximum run time. Only the final ping is required:
on its own it reports success or failure.

## Inputs

| Input | Default | What it does |
| --- | --- | --- |
| `ping-url` | (required) | The check's ping address. Keep it in a secret. |
| `status` | `success` | `start`, `success`, `failure`, `cancelled`, `skipped`, `log`, or an exit code from 0 to 255. Pass `${{ job.status }}` in the final step. `skipped` sends nothing. |
| `message` | | Text sent with the ping: a progress line for `log`, or a summary. Downbeat keeps the first 10 KB. |
| `metrics` | | Values for the check's assertions, one `name:number` per line, such as `rows:1200`. A success that breaks an assertion counts as a failure. |
| `run-id` | run id and attempt | Ties the start and finish of one run together. |
| `run-url` | this run's page | The link shown with the ping in Downbeat. |
| `fail-on-error` | `false` | Fail the step when Downbeat can't be reached or refuses the ping. By default it only warns, so monitoring never breaks your pipeline. |

## Long jobs

For jobs that run a long time, such as AI agents or big data loads, give the
check a heartbeat in Downbeat and send `log` pings as the job works. If no
ping arrives within the heartbeat, Downbeat alerts that the run stalled:

```yaml
      - uses: downbeat-hq/ping-action@v1
        with:
          ping-url: ${{ secrets.DOWNBEAT_PING_URL }}
          status: log
          message: loaded 3 of 8 tables
```

## Without the action

The action is a thin wrapper around `curl`. The check page in Downbeat also
has copy-and-paste snippets for GitHub Actions and GitLab CI that need nothing
but `curl`.

## Releasing

Raise `VERSION` (X.Y.Z) in a pull request and merge it. Once the Test
workflow passes on main, the Release workflow creates the GitHub release
`vX.Y.Z` and moves the major tag (`v1`) to it. Workflows pin `@v1`.

## License

Apache 2.0
