# Tasks: Backupy Postgres apek (PITR + LTR) i zdalny stan Terraform

**Input**: `specs/4-postgres-backups/` (plan, spec, research, data-model, contracts, quickstart)

`[P]`: można robić równolegle (inne pliki). **Operator**: krok wykonuje człowiek.

## Phase 1: Sprawdzenie założeń

- [X] T001 Pełny cykl WAL-G 3.0.9 z prawdziwym PostgreSQL 18 na PC (WAL, kopia bazowa samym kluczem publicznym, odtworzenie do chwili kluczem prywatnym); wynik w specs/4-postgres-backups/research.md (R1). Niepowodzenie zatrzymuje resztę

## Phase 2: US1 - Stan Terraform w B2 (P1)

**Goal**: stan przetrwa awarię PC. **Independent Test**: quickstart.md, krok 1.

- [X] T002 [US1] Backend `s3` w terraform/backend.tf (data-model.md: B2 "Stan Terraform", Sekrety "Klucz B2 do stanu")
- [X] T003 [US1] Po T007, przez `uvx b2`: bucket `example-terraform-state`, klucz do niego i plik `~/.config/ops-stack/b2-credentials` według specs/4-postgres-backups/quickstart.md, krok 1
- [X] T004 [US1] Przeniesienie stanu, `plan` bez zmian, odczyt starszej wersji, próba `use_lockfile`; wyniki w specs/4-postgres-backups/quickstart.md i terraform/NOTES.md

## Phase 3: US4 - Bucket i klucz, które nie pozwalają kasować (P1)

**Goal**: przejęty VPS nie niszczy kopii. **Independent Test**: quickstart.md, krok 6.

- [X] T005 [US4] Moduł terraform/modules/app-backup/ (bucket, retencja, klucz) według data-model.md: B2 "Kopie apki", "PITR", "LTR"
- [X] T006 [US4] Provider `b2`, moduł dla każdej apki i wynik `sensitive` w terraform/main.tf, variables.tf, versions.tf, outputs.tf, terraform.tfvars.example
- [X] T007 [US4] **Operator**: klucz B2 dla Terraform w terraform/terraform.tfvars (data-model.md: Sekrety "Klucz B2 dla Terraform")
- [X] T008 [US4] Pokazanie `terraform plan`, potem `apply` dla `demo`; wynik w specs/4-postgres-backups/quickstart.md, krok 2

## Phase 4: US2 - Odtworzenie do wybranej chwili (P1)

**Goal**: baza `demo` odtwarza się do minuty. **Independent Test**: quickstart.md, krok 4.

- [X] T009 [P] [US2] Testy polecenia według contracts/app-backup-cli.md, na prawdziwym Postgresie 18, w ansible/tests/app-backup.sh
- [X] T010 [US2] Skrypty ansible/roles/backup/files/: `app-backup`, `walg`, `archive-wal`, `init-app-role.sh` (contracts/app-backup-cli.md, contracts/database-setup.md; data-model.md: B2 "PITR", "LTR")
- [X] T011 [US2] Rola ansible/roles/backup/ (WAL-G z sumą kontrolną, konfiguracja, klucz B2 z `terraform output`, timery systemd) i wpis w ansible/baseline.yml (data-model.md: Sekrety "Klucz B2 apki")
- [X] T012 [US2] **Operator**: para kluczy GPG; prywatny do KeePassXC, publiczny do ansible/roles/backup/files/backup-public.asc (data-model.md: Sekrety "Klucz GPG prywatny")

## Phase 5: US5 - Nowa apka z backupem bez ręcznej pracy (P2)

**Goal**: te same polecenia co dotąd. **Independent Test**: quickstart.md, kroki 3 i 7.

- [ ] T013 [P] [US5] Przypadki w ansible/tests/new-app.sh i ansible/tests/fakes/: rola `app`, podpięcia, `postgres_conf`, odmowa bez baseline, brak zmian przy powtórce
- [ ] T014 [US5] Zmiany w ansible/roles/new_app/ (data-model.md: Baza apki "Superuser", "Rola apki"; Sekrety "Hasło roli `app`", "Hasło superusera bazy")
- [ ] T015 [US5] **Operator** usuwa bazę `app-demo-db` i `DATABASE_URL`; potem `baseline.yml`, `new-app.yml`, ponowny deploy i powtórka bez zmian. Wyniki w specs/4-postgres-backups/quickstart.md, kroki 3 i 7

## Phase 6: Próby na `demo` (US2, US3, US4)

- [ ] T016 [US2] Odtworzenie do chwili i `promote`; wynik w specs/4-postgres-backups/quickstart.md, krok 4
- [ ] T017 [US3] Odtworzenie z długoterminowego zrzutu; wynik w specs/4-postgres-backups/quickstart.md, krok 5
- [ ] T018 [US4] Granice klucza z VPS-a i odzyskanie ukrytego pliku; wynik w specs/4-postgres-backups/quickstart.md, krok 6
- [ ] T019 [US2] Praca przy zatrzymanym Coolify (**Operator** zatrzymuje je przez `sudo`); wynik w specs/4-postgres-backups/quickstart.md, krok 8

## Phase 7: Dokumentacja i przegląd

- [ ] T020 [P] Panel backupu w grafana/app-dashboard.json i reguły w ansible/tests/offline.sh; **Operator** importuje dashboard
- [ ] T021 [P] SETUP.md, APP_CONTRACT.md, NOTES.md, terraform/NOTES.md, ansible/NOTES.md
- [ ] T022 Przegląd kodu i bezpieczeństwa całej zmiany, poprawki, pełne ansible/tests/offline.sh

## Dependencies

- T001 przed wszystkim. T002 -> T007 -> T003 -> T004 -> T008.
- T005 -> T006 -> T007 -> T008. T009 powstaje ze specyfikacji, bez patrzenia na T010.
- T008, T011, T012 i T014 -> T015 -> T016-T019. T022 na końcu.

## Parallel Example

T005-T006, T009 i T013 dotykają różnych plików. Mogą iść równolegle, zanim operator skończy T007.

## Implementation Strategy

Najpierw T001-T004: stan Terraform jest bezpieczny, zanim trafią do niego nowe sekrety. Potem kod bez kontaktu z żywymi
zasobami, na końcu kroki na `demo`.
