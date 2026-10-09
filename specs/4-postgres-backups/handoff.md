# Handoff: 4-postgres-backups, 2026-10-08

## What was done

- Spec, plan i zadania na branchu `issue-4`; plan zatwierdzony przez operatora.
- T002: `terraform/backend.tf` (stan w B2). T005: moduł `terraform/modules/app-backup/`. T006: moduł podpięty dla każdej apki.
- Kod Terraform przechodzi `fmt` i `validate`. Na żywo niczego jeszcze nie uruchomiono: stan jest lokalny, bucketów nie ma.

## Decisions made this session

- Retencja: 14 dni do chwili, tygodniowe zrzuty przez 12 miesięcy. Apka łączy się zwykłą rolą, nie superuserem.
- WAL-G 3.0.9, nie nowszy: od 3.0.10 kopie bazowe nie działają z B2 (wal-g#2874).
- Szyfrowanie jedną parą GPG dla wszystkich apek; klucz prywatny tylko w KeePassXC.

## Gate state

`approvals.plan: approved`, `stage: implementing`.

## What did not work or is blocked

- T001 (WAL-G 3.0.9 z PostgreSQL 18 na PC): polecenie dwa razy zablokowała kontrola uprawnień. Część backupowa
  (T009 i dalej) czeka na wynik.
- T003 i T007 wymagają operatora: bucket stanu i klucze B2 (`quickstart.md`, krok 1).
- Na tym branchu `terraform` i playbooki nie działają do czasu przeniesienia stanu (T004).

## Next step

Uruchomić T001, gdy operator na to pozwoli. Równolegle operator może zrobić T003 i T007.
