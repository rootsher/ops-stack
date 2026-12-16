# Handoff: 3-container-log-levels, 2026-12-16

## What was done

- Spec, plan, kontrakt (`contracts/log-levels.md`), zadania; plan zatwierdzony (`702c944`).
- T001-T006 gotowe: `loki.process "container_level"` w `ansible/roles/alloy/templates/config.alloy.j2`
  (PostgreSQL, WAL-G, JSON z `level` i liczbami pino, powrót do priorytetu journald), test zachowania na
  prawdziwym Alloy w `ansible/tests/offline.sh` (17 próbek), ADR-0019, CHANGELOG, odnośnik w kontrakcie etykiet.
- `ansible/tests/offline.sh`: ALL OFFLINE CHECKS PASSED (Alloy v1.22.0).

## Decisions made this session

- Najwyższy poziom `crit` (słownik journald), nie `critical` z issue.
- Linie pomocnicze PostgreSQL (`DETAIL`, `HINT`, `STATEMENT`...) mają `info`: jeden błąd SQL = jedna linia `error`.
- Liczbowe poziomy pino obsługiwane (poza tekstem issue).
- Operator zgodził się na próbę na `demo` bez pytania (playbook + wymuszony błąd SQL).

## Gate state

`approvals.plan: approved`, `stage: implementing`. Implementację ocenia operator w PR.

## What did not work or is blocked

Nic.

## Next step

T007: `ansible-playbook baseline.yml -l demo`, potem sprawdzenia z `quickstart.md`.
