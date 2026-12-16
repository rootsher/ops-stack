# Implementation Plan: Poziomy logów kontenerów z treści linii

**Branch**: `issue-3` | **Date**: 2026-12-16 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/3-container-log-levels/spec.md`

## Summary

Logi kontenerów dostają dziś `level` z priorytetu journald, więc wszystko ze stderr (cały PostgreSQL i
WAL-G) jest `error`. W szablonie Alloy dochodzi jeden komponent `loki.process "container_level"`
między źródłem journald a obecnym `loki.process "journal"`: tylko dla `source="container"` rozpoznaje
poziom w treści (PostgreSQL, WAL-G, JSON z `level`), mapuje go na słownik journald i nadpisuje
etykietę `level`; bez rozpoznania zostaje dotychczasowa wartość. Test offline uruchamia ten komponent
na prawdziwym Alloy z próbkami z `demo`. Etykiety i dashboard bez zmian.

## Technical Context

**Language/Version**: Grafana Alloy (składnia River), szablon Jinja2 w roli Ansible; Bash w testach

**Primary Dependencies**: Alloy z repozytorium Grafany na VPS (wersja jak dziś, lokalnie v1.22.0)

**Storage**: N/A (Loki w Grafana Cloud, bez zmian)

**Testing**: `ansible/tests/offline.sh` (render + `alloy validate` + nowy test zachowania na `alloy run`
z `loki.source.api` i `loki.echo`); próba na `demo` wg `quickstart.md`

**Target Platform**: VPS apek (Ubuntu 24.04), Alloy bez roota, logi z journald

**Project Type**: konfiguracja infrastruktury (rola Ansible)

**Performance Goals**: kilka wyrażeń regularnych na linię kontenera; ruch na `demo` to setki linii na
godzinę, bez znaczenia dla CPU

**Constraints**: żadnych nowych etykiet (kardynalność, kontrakt dashboardu); logi systemowe nietknięte;
VPS nie zależy od ops-stack (zmiana jest tylko w konfiguracji Alloy na VPS)

**Scale/Scope**: 1 szablon, 1 test, dokumentacja kontraktu; wszystkie VPS-y apek przy następnym
przebiegu `baseline.yml`

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Prostota**: jeden komponent, jedno mapowanie w `stage.template`; bez list kontenerów i bez
  konfigurowalnych formatów. Liczbowe poziomy pino to jedna linia mapowania, nie osobny mechanizm. PASS.
- **II. Weryfikowalność**: test zachowania offline na prawdziwym Alloy (oblewa bez nowego komponentu) i
  próba na `demo` z `quickstart.md`. PASS.
- **III. Jawność decyzji**: decyzje w `research.md`; zmiana znaczenia `level` dla kontenerów jako
  ADR-0019 (krótki), wpis w `CHANGELOG.md`. PASS.

Ponownie po fazie 1: bez zmian, PASS.

## Project Structure

### Documentation (this feature)

```text
specs/3-container-log-levels/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/log-levels.md
└── tasks.md             # /speckit-tasks
```

### Source Code (repository root)

```text
ansible/roles/alloy/templates/config.alloy.j2   # nowy loki.process "container_level"; source.journal
                                                # kieruje do niego; komentarz o PRIORITY poprawiony
ansible/tests/offline.sh                        # test zachowania na alloy run (skip bez binarki)
specs/3-ansible-agent-baseline/contracts/telemetry-labels.md  # odnośnik do contracts/log-levels.md
docs/adr/0019-container-log-level-from-content.md
docs/adr/README.md                              # wpis ADR-0019
CHANGELOG.md
ansible/NOTES.md                                # jedno zdanie o poziomach kontenerów, jeśli opisuje logi
```

**Structure Decision**: zmiana mieści się w istniejącej roli `alloy`; żadnych nowych plików roli.
`grafana/app-dashboard.json` bez zmian (grupuje po `level`, nie filtruje konkretnych wartości).

## Ryzyka i wycofanie

- Błąd w regule: najgorzej linia kontenera dostaje zły poziom albo zostaje przy journald; dostarczanie
  logów działa dalej (`alloy validate` i test zachowania przed wdrożeniem).
- Historia w Loki ma stare poziomy do końca retencji (14 dni); porównania sprzed zmiany są zawyżone.
- Wycofanie: revert commitu i `ansible-playbook baseline.yml`; Alloy przeładowuje konfigurację handlerem.

## Complexity Tracking

Brak naruszeń.
