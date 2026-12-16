# ADR-0019: Container log level from the line content, not from the stream

- **Status:** Accepted
- **Date:** 2026-12-16

## Context

Docker's journald driver gives each container line a journal priority from the stream it came from: stdout is `info`,
stderr is `error`. Alloy copies that priority into the `level` label. PostgreSQL and WAL-G write all their output to
stderr, so nearly every database line on `demo` was `error`, including checkpoints and backups. For containers the
`error` level meant nothing, and filters or alerts on it could not work.

## Decision

- Alloy gets a component `loki.process "container_level"` between the journal source and the existing
  `loki.process "journal"`. It runs only for `source="container"` and sets `level` from the line content when the line
  has a recognised level:
  - PostgreSQL lines with the default `log_line_prefix` of the image (timestamp, process id, then the level);
  - WAL-G lines starting with `INFO:`, `WARNING:` or `ERROR:` followed by a date (any program writing that prefix is
    read the same way);
  - JSON lines with a `level` field, including numeric pino levels.
- Levels use journald's vocabulary: `debug`, `info`, `notice`, `warning`, `error`, `crit`. The highest level is `crit`,
  as journald names it, not `critical`.
- PostgreSQL helper lines (`DETAIL`, `HINT`, `STATEMENT`, `CONTEXT`, `LOCATION`, `QUERY`) are `info`. They belong to
  the main line, which carries the error, so each error is counted once.
- A line without a recognised level keeps the journal priority. System logs are not changed.
- No new labels. The full mapping is in [log-levels.md](../../specs/3-container-log-levels/contracts/log-levels.md).

## Consequences

- The `error` level in container logs means an error, so panels grouped by level and filters on `error` are useful.
- Loki keeps old lines with their old level until the 14-day retention ends, so comparisons across the change date
  are inflated.
- An app whose PostgreSQL uses another `log_line_prefix` gets no level from the content; its lines keep the journal
  priority, as before.
- A JSON line with a level the mapping does not know keeps the journal priority.
- The rule runs on each VPS, so every app gets it without any change in `ops-stack`.

## Alternatives considered

- Changing what PostgreSQL and WAL-G log and where (`logging_collector`, `log_destination`): out of scope, and it
  would move the logs out of journald, which the baseline reads.
- Listing the container names that get the content rule: brittle, since every new app or database image would need
  a change.
