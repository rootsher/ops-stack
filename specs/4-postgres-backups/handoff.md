# Handoff: 4-postgres-backups, 2026-10-08

## What was done

- T002-T008: stan Terraform jest w B2, a `demo` ma bucket `example-app-demo` i klucz `app-demo-vps` bez prawa kasowania.
  Wyniki: `quickstart.md`, kroki 1 i 2.
- `terraform` i `ansible/inventory.sh` działają na nowym stanie.

## Decisions made this session

- Retencja: 14 dni do chwili, tygodniowe zrzuty przez 12 miesięcy. Apka łączy się zwykłą rolą, nie superuserem.
- WAL-G 3.0.9, nie nowszy: od 3.0.10 kopie bazowe nie działają z B2 (wal-g#2874).
- Szyfrowanie jedną parą GPG dla wszystkich apek; klucz prywatny tylko w KeePassXC.

## Gate state

`approvals.plan: approved`, `stage: implementing`.

## What did not work or is blocked

- T001 (WAL-G 3.0.9 z PostgreSQL 18 na PC): polecenie trzy razy zablokowała kontrola uprawnień. Część backupowa
  (T009 i dalej) czeka na wynik.

## Next step

Uruchomić T001, gdy operator na to pozwoli. Od wyniku zależy reszta (T009-T022).
