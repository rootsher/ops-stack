# Tasks: Ansible - wspólny zestaw agentów na VPS apki

**Input**: dokumenty z `specs/3-ansible-agent-baseline/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/telemetry-labels.md

## Format: `[ID] [P?] [Story] Opis`

- **[P]**: można robić równolegle (inne pliki, brak zależności)
- **[US1]**: świeży VPS w Coolify, **[US2]**: telemetria, **[US3]**: powtórny przebieg
- **(operator)**: wymaga kont, haseł lub zgody operatora

## Phase 1: Setup

- [X] T001 Utworzyć projekt Ansible: `ansible/pyproject.toml`, `ansible/uv.lock`, `ansible/ansible.cfg`, `ansible/.gitignore`
- [X] T002 [P] Dodać klucz SSH operatora do nowych serwerów w `terraform/main.tf`, `terraform/variables.tf`, `terraform/terraform.tfvars.example`

## Phase 2: Foundational

- [X] T003 Napisać inwentarz z `terraform output` w `ansible/inventory.sh` (Apka.nazwa i Apka.ansible_host z data-model.md)
- [X] T004 Napisać `ansible/baseline.yml` ze sprawdzeniem wstępnym, `ansible/group_vars/all.yml` i `ansible/secrets.example.yml` (Sekrety.coolify_api_token i Sekrety.grafana_cloud_token z data-model.md)

## Phase 3: User Story 1 - Świeży VPS staje się celem wdrożeń (P1)

**Independent Test**: quickstart.md, sekcja 3

- [X] T005 [P] [US1] Napisać rolę `ansible/roles/docker/`: logowanie tylko kluczem, limit dziennika, przypięty Docker, `daemon.json`, pakiety wymagane przez Coolify
- [X] T006 [P] [US1] Napisać rolę `ansible/roles/coolify_server/` według tabeli stanów "Serwer w Coolify" z data-model.md

## Phase 4: User Story 2 - Logi i metryki w Grafanie (P1)

**Independent Test**: quickstart.md, sekcja 4

- [X] T007 [P] [US2] Napisać rolę `ansible/roles/alloy/` zgodną z contracts/telemetry-labels.md, z dowodem przyjęcia danych
- [X] T008 [P] [US2] Przygotować `grafana/app-dashboard.json` ze zmienną `$app`

## Phase 5: User Story 3 - Powtórne uruchomienie (P1)

**Independent Test**: quickstart.md, sekcja 5

- [X] T009 [US3] Napisać `ansible/tests/offline.sh`: lint, składnia, inwentarz, konfiguracja Alloy, etykiety dashboardu, sekrety poza Gitem

## Phase 6: Polish

- [X] T010 [P] Napisać `ansible/NOTES.md`, zaktualizować `terraform/NOTES.md` i `NOTES.md` (status, podział #3/#4/#5)
- [X] T011 Przegląd kodu i bezpieczeństwa; poprawić znalezione błędy

## Phase 7: Weryfikacja na żywo (operator)

- [X] T012 (operator) Przygotowanie kluczy i tokenów: quickstart.md, sekcja 2
- [X] T013 [US1] (operator) Świeży VPS: quickstart.md, sekcja 3
- [X] T014 [US2] (operator) Grafana: quickstart.md, sekcja 4
- [ ] T015 [US3] (operator) Powtórny przebieg, restart i błędy: quickstart.md, sekcje 5 i 6 (zostało: restart VPS przy wyłączonym Coolify, wymaga `sudo`)

## Dependencies

- T001 -> T003 -> T004 -> T005, T006, T007 -> T009 -> T011 -> T012-T015
- T002 i T008 nie zależą od innych zadań; T010 po T005-T009.
- US1 i US2 można pisać równolegle; US3 sprawdza obie.

## Parallel Example

T005, T006, T007 i T008 dotyczą osobnych katalogów i mogą powstać jednocześnie.

## Implementation Strategy

MVP to US1. PR powstaje po T011; zamyka #3 i #5 dopiero po T015.
