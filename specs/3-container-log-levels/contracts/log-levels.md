# Kontrakt: wartość `level` logów

Rozszerza `specs/3-ansible-agent-baseline/contracts/telemetry-labels.md`; etykiety bez zmian.

Wartości: `debug`, `info`, `notice`, `warning`, `error`, `crit` (logi systemowe mogą mieć też `emerg`
i `alert` z journald).

## Logi systemowe (`source="system"`)

Priorytet journald, bez zmian.

## Logi kontenerów (`source="container"`)

Formaty się nie nakładają (cyfra, słowo wielkimi literami, `{` na początku). Mapowanie jest wspólne dla
wszystkich formatów, więc np. `"level":"panic"` w JSON też daje `crit`. Pierwszy pasujący format wyznacza poziom; brak dopasowania lub nieznana wartość = priorytet journald
(stdout `info`, stderr `error`).

| Format | Rozpoznanie | Mapowanie |
|---|---|---|
| PostgreSQL | `<data> <czas> <strefa> [<pid>] POZIOM:  ` na początku linii | `DEBUG1`-`DEBUG5` → `debug`; `LOG`, `INFO`, `DETAIL`, `HINT`, `STATEMENT`, `CONTEXT`, `LOCATION`, `QUERY` → `info`; `NOTICE` → `notice`; `WARNING` → `warning`; `ERROR` → `error`; `FATAL`, `PANIC` → `crit` |
| WAL-G | `INFO:`, `WARNING:`, `ERROR:` i data `RRRR/` na początku linii | `info`, `warning`, `error` |
| JSON | linia zaczyna się od `{` (po ewentualnych spacjach), pole `level` (wielkość liter bez znaczenia) | `trace`, `debug`, 10, 20 → `debug`; `info`, 30 → `info`; `notice` → `notice`; `warn`, `warning`, 40 → `warning`; `error`, 50 → `error`; `fatal`, `critical`, 60 → `crit` |

## Próbki testowe (wejście → oczekiwany `level`)

| Strumień | Linia | `level` |
|---|---|---|
| stderr | `2026-12-16 09:44:33.983 GMT [29] LOG:  checkpoint starting: time` | `info` |
| stderr | `2026-12-16 09:41:12.505 GMT [39264] ERROR:  syntax error at or near "x"` | `error` |
| stderr | `2026-12-16 09:41:12.505 GMT [39264] STATEMENT:  SELECT x` | `info` |
| stderr | `2026-12-16 09:41:12.505 GMT [1] FATAL:  terminating` | `crit` |
| stderr | `2026-12-16 09:41:12.505 GMT [1] WARNING:  w` | `warning` |
| stderr | `INFO: 2026/12/16 09:41:19.419363 FILE PATH: x.lz4` | `info` |
| stderr | `ERROR: 2026/12/16 09:41:19.419363 upload failed` | `error` |
| stdout | `{"level":"warn","msg":"m"}` | `warning` |
| stderr | `{"level":"info","msg":"m"}` | `info` |
| stdout | `{"level":50,"msg":"m"}` | `error` |
| stderr | `{"level":"verbose"}` | `error` |
| stderr | `plain text ERROR: inside` | `error` |
| stdout | `plain text` | `info` |
| system, err | `2026-12-16 09:44:33.983 GMT [29] LOG:  x` | `error` |
