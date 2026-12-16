# Tasks: Poziomy logów kontenerów z treści linii

**Input**: `specs/3-container-log-levels/` (plan.md, spec.md, research.md, data-model.md, contracts/log-levels.md, quickstart.md)

**Tests**: wymagane przez spec (FR-006, SC-004): test zachowania w `ansible/tests/offline.sh`, pisany z
tabeli próbek w `contracts/log-levels.md`, nie z implementacji.

## Format: `[ID] [P?] [Story] Description`

## Phase 1: Setup / Phase 2: Foundational

Brak: rola `alloy` i testy offline już istnieją.

---

## Phase 3: User Story 1 - Błędy w Grafanie to naprawdę błędy (Priority: P1) MVP

**Goal**: linie PostgreSQL i WAL-G z kontenera mają poziom z treści.

**Independent Test**: `ansible/tests/offline.sh`, próbki PostgreSQL i WAL-G z `contracts/log-levels.md`.

- [X] T001 [US1] Test zachowania w `ansible/tests/offline.sh` (sekcja 4, po `alloy validate`): wyciąć
  blok `loki.process "container_level"` z wyrenderowanego `$TMP/alpha.alloy`, podmienić `forward_to` na
  `loki.echo`, dodać `loki.source.api` na 127.0.0.1 i wolnym porcie, uruchomić `alloy run`, wysłać
  próbki PostgreSQL i WAL-G z `contracts/log-levels.md` (strumień = etykieta `level` `info`/`error`,
  `source="container"`), porównać `level` z tabelą; brak binarki `alloy` = `skip`, brak komponentu = `FAIL`.
- [X] T002 [US1] Komponent `loki.process "container_level"` w
  `ansible/roles/alloy/templates/config.alloy.j2`: `loki.source.journal "vps"` kieruje do niego, on do
  `loki.process.journal`; w `stage.match {source="container"}` regex PostgreSQL i WAL-G do pola
  `content_level` (data-model.md: `content_level`), `stage.template` z mapowaniem z kontraktu i powrotem
  do `{{ .level }}`, `stage.labels`. Poprawić komentarz o PRIORITY przy `loki.relabel "journal"`.

**Checkpoint**: T001 przechodzi dla próbek PostgreSQL i WAL-G.

---

## Phase 4: User Story 3 - Reszta zachowuje się jak dziś (Priority: P1)

**Goal**: linie bez poziomu i logi systemowe bez zmian, bez nowych etykiet.

- [X] T003 [US3] Dopisać do testu z T001 próbki zwykłego tekstu (stdout/stderr) i linii systemowej z
  `contracts/log-levels.md` oraz sprawdzenie, że każdy wpis ma tylko etykiety, z którymi wszedł
  (`source`, `level`), w `ansible/tests/offline.sh`; poprawić T002, jeśli oblewa.

---

## Phase 5: User Story 2 - Logi apek w JSON z własnym poziomem (Priority: P2)

**Goal**: JSON z polem `level` (tekst lub liczba pino) ma poziom z treści.

- [X] T004 [US2] Dopisać próbki JSON z `contracts/log-levels.md` do testu w `ansible/tests/offline.sh`.
- [ ] T005 [US2] `stage.match` dla linii zaczynających się od `{` ze `stage.json` (`content_level` z
  `level`) i wpisy JSON/pino w mapowaniu `stage.template` w
  `ansible/roles/alloy/templates/config.alloy.j2`.

---

## Phase 6: Polish

- [X] T006 [P] ADR `docs/adr/0019-container-log-level-from-content.md` i wpis w `docs/adr/README.md`;
  odnośnik do `specs/3-container-log-levels/contracts/log-levels.md` w
  `specs/3-ansible-agent-baseline/contracts/telemetry-labels.md`; wpis w `CHANGELOG.md`; zdanie w
  `ansible/NOTES.md`, jeśli opisuje poziomy logów.
- [ ] T007 Próba na `demo` wg `quickstart.md` (playbook, checkpoint `info`, błąd SQL `error`, drugi
  przebieg `changed=0`); wynik zapisać w `specs/3-container-log-levels/quickstart.md`.

## Dependencies

- T001 → T002 → T003 → T004 → T005 (ten sam plik testu i szablonu, kolejno).
- T006 niezależne od T003-T005 (inne pliki), po T002.
- T007 po wszystkich zmianach w szablonie.

## Implementation Strategy

MVP = Phase 3 (PostgreSQL i WAL-G, główny problem z issue). Potem US3 jako siatka bezpieczeństwa,
US2, dokumentacja i próba na żywo.
