# Handoff: 3-container-log-levels, 2026-12-16

## What was done

- PR #16 (`Closes #3`): `loki.process "container_level"` w `ansible/roles/alloy/templates/config.alloy.j2`
  (PostgreSQL, WAL-G, JSON z `level` i liczbami pino; powrót do priorytetu journald), test zachowania na prawdziwym
  Alloy w `ansible/tests/offline.sh` (17 próbek), ADR-0019, CHANGELOG, `ansible/NOTES.md`, odnośnik w kontrakcie etykiet.
- Testy offline przechodzą. Na `demo` wdrożone (wersja z poprawkami z przeglądu): checkpoint `info`, błąd SQL
  `error`, `STATEMENT:` `info`, WAL-G `INFO:` `info`, etykiety bez zmian.
- Poprawki z przeglądu kodu: brak etykiety journald nie daje `<no value>`; opis nienakładających się formatów.

## Decisions made this session

- Najwyższy poziom `crit` (słownik journald), nie `critical` z issue.
- Linie pomocnicze PostgreSQL mają `info`: jeden błąd SQL = jedna linia `error`.
- Liczbowe poziomy pino obsługiwane (poza tekstem issue).
- Prefiks `INFO:`/`WARNING:` + data `RRRR/` jest czytany tak samo w każdym kontenerze, nie tylko z WAL-G (opisane w ADR).

## Gate state

`approvals.plan: approved`, `stage: handed-off`. Implementację ocenia operator w PR #16.

## What did not work or is blocked

- SC-001 (mniej niż 5% linii bazy z `error` w ciągu godziny) zmierzone tylko przez pierwsze minuty; godzinny wynik
  do odczytania w panelu "Log lines by level".

## Next step

Operator przegląda i merguje PR #16.
