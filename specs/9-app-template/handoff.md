# Handoff: 9-app-template, 2026-10-08

## What was done

- PR otwarty: <https://github.com/rootsher/ops-stack/pull/11> (`Closes #9`). Zadania T001-T016 gotowe.
- `ansible/new-app.yml` z rolą `new_app`, wspólne CI `.github/workflows/app-ci.yml`, testy na atrapach.
- `SETUP.md` (odtworzenie od zera) i `APP_CONTRACT.md` (wymagania wobec apki).
- Repo `rootsher/app-template` (szablon) i `rootsher/app-demo` utworzone z niego. `demo-app.example.com` działa na
  szablonie z bazą. Wyniki na żywo: `quickstart.md`.

## Decisions made this session

- Push do `main` wdraża od razu, CI nie blokuje (wybór operatora).
- Baza na obrazie Debiana, nie Alpine: ułatwi #4 i uniknie różnic sortowania.
- Istniejące apki przenosi się do repo utworzonego z szablonu. Tryb podłączania obcego repo dopiero, gdy pojawi się potrzeba.
- Bazę uruchamia `POST /deploy`, bo `/databases/<uuid>/start` nie zapisuje `started_at`.

## Gate state

`approvals.plan: approved`, `stage: handed-off`. Implementację ocenia operator w PR.

## What did not work or is blocked

- CI w `app-template` i `app-demo` jest czerwone do merge'u PR #11 (odwołanie do `@main`).
- Na żywo nie sprawdzono tworzenia rekordu DNS ani całkiem nowego VPS.
- Przyjęte na razie ryzyka z przeglądu bezpieczeństwa: użytkownik bazy jest superuserem (do decyzji w #4), obrazy
  przypięte tagiem bez digestu, kontener może zmieniać własne pliki, `/api/ready` bez limitu zapytań.
- Token Coolify wygasa ok. 2027-01-13.

## Next step

Operator przegląda i merguje PR #11, potem ponawia CI na `main` w `app-template` i `app-demo`. Następne jest #4.
