# Feature Specification: Poziomy logów kontenerów z treści linii, nie ze strumienia

**Feature Branch**: `issue-3`

**Created**: 2026-12-16

**Status**: Draft

**Input**: Issue #3 - "Poziomy logów kontenerów: stderr to nie błąd". Logi kontenerów dostają poziom
ze strumienia, którym przyszły (stdout = `info`, stderr = błąd). PostgreSQL i WAL-G piszą cały log na
stderr, więc w Grafanie prawie wszystkie linie kontenerów na `demo` wyglądają jak błędy. Poziom ma
wynikać z treści wiadomości.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Błędy w Grafanie to naprawdę błędy (Priority: P1)

Jako operator chcę, żeby panel "Log lines by level" i filtr na poziom `error` pokazywały tylko linie,
które same mówią o błędzie, a zwykłe komunikaty bazy danych i backupu były widoczne jako `info`.

**Why this priority**: To cały sens issue: dziś poziom `error` dla kontenerów nic nie znaczy, więc
nie da się po nim szukać problemów ani ustawić na nim alertu.

**Independent Test**: Na `demo` wywołać checkpoint bazy i celowo błędne zapytanie SQL, potem w
Grafanie sprawdzić poziom obu linii.

**Acceptance Scenarios**:

1. **Given** linia PostgreSQL z poziomem `LOG` (np. zakończony checkpoint), **When** trafia do
   Grafany, **Then** ma poziom `info`.
2. **Given** celowo błędne zapytanie SQL, **When** linia `ERROR` PostgreSQL trafia do Grafany,
   **Then** ma poziom `error`.
3. **Given** linia PostgreSQL `WARNING`, **When** trafia do Grafany, **Then** ma poziom `warning`;
   linia `NOTICE` ma `notice`; `INFO` ma `info`; `FATAL` i `PANIC` mają `crit`.
4. **Given** linia WAL-G zaczynająca się od `INFO:`, **When** trafia do Grafany, **Then** ma poziom
   `info`; `WARNING:` daje `warning`, `ERROR:` daje `error`.

---

### User Story 2 - Logi apek w JSON z własnym poziomem (Priority: P2)

Jako autor apki chcę, żeby linia logu w formacie JSON z polem `level` miała w Grafanie ten poziom,
niezależnie od tego, czy framework pisze na stdout czy na stderr.

**Why this priority**: Frameworki apek często logują JSON-em, a część pisze ostrzeżenia i błędy na
stdout (wtedy dziś wyglądają jak `info`) albo wszystko na stderr.

**Independent Test**: Wysłać z kontenera linię JSON z `level` równym `warn` na stdout i linię z
`level` równym `info` na stderr, sprawdzić poziomy w Grafanie.

**Acceptance Scenarios**:

1. **Given** linia JSON z `"level":"warn"` na stdout, **When** trafia do Grafany, **Then** ma poziom
   `warning`.
2. **Given** linia JSON z `"level":"info"` na stderr, **When** trafia do Grafany, **Then** ma poziom
   `info`.
3. **Given** linia JSON z liczbowym poziomem w konwencji pino (np. `50`), **When** trafia do Grafany,
   **Then** ma odpowiadający poziom (`error`).

---

### User Story 3 - Reszta zachowuje się jak dziś (Priority: P1)

Jako operator chcę, żeby linie bez rozpoznawalnego poziomu i logi systemowe zachowały dzisiejszy
poziom, a etykiety i dashboard się nie zmieniły.

**Why this priority**: Zmiana nie może zgubić informacji, którą dziś daje strumień, ani zepsuć
dashboardu i zapytań.

**Independent Test**: Testy offline wyrenderowanej konfiguracji plus porównanie zestawu etykiet
logów na `demo` przed zmianą i po niej.

**Acceptance Scenarios**:

1. **Given** zwykła linia tekstu bez poziomu na stderr, **When** trafia do Grafany, **Then** ma
   poziom `error`, jak dziś.
2. **Given** linia logu systemowego (`source="system"`) zawierająca słowo `ERROR` w treści, **When**
   trafia do Grafany, **Then** jej poziom pochodzi z priorytetu journald, jak dziś.
3. **Given** dowolna linia kontenera, **When** trafia do Grafany, **Then** ma te same etykiety co
   dziś i żadnej nowej.

### Edge Cases

- Linia JSON z polem `level` o nieznanej wartości (np. `"verbose"`): poziom zostaje z priorytetu
  journald.
- Linia, która tylko zawiera słowo `ERROR` w środku tekstu (np. komunikat apki cytujący błąd), a nie
  ma go w miejscu poziomu: poziom zostaje z priorytetu journald.
- Linia PostgreSQL wieloliniowa (np. `DETAIL:`, `STATEMENT:` po `ERROR:`): każda linia oceniana
  osobno; linie z `DETAIL`, `HINT`, `STATEMENT`, `CONTEXT` dostają poziom zgodny z ich znaczeniem
  informacyjnym (patrz Założenia).
- Poziomy `DEBUG1`-`DEBUG5` PostgreSQL: `debug`.
- Wielkość liter w JSON (`"WARN"`, `"Error"`): rozpoznawane bez względu na wielkość liter.
- Linie odrzucane już dziś (Alloy o swoich błędach wysyłki, `coolify-sentinel`): nadal odrzucane.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Dla logów kontenerów poziom MUST być brany z treści linii, gdy linia ma rozpoznawalny
  poziom w jednym z trzech formatów: PostgreSQL (poziom po znaczniku czasu i identyfikatorze
  procesu), WAL-G (poziom z dwukropkiem na początku linii), JSON z polem `level`.
- **FR-002**: Poziomy MUST być mapowane na istniejący zestaw wartości: `debug`, `info`, `notice`,
  `warning`, `error`, `crit`. PostgreSQL: `DEBUG1`-`DEBUG5` → `debug`, `LOG`/`INFO` → `info`,
  `NOTICE` → `notice`, `WARNING` → `warning`, `ERROR` → `error`, `FATAL`/`PANIC` → `crit`.
  WAL-G: `INFO` → `info`, `WARNING` → `warning`, `ERROR` → `error`. JSON: `trace`/`debug` → `debug`,
  `info` → `info`, `notice` → `notice`, `warn`/`warning` → `warning`, `error` → `error`,
  `fatal`/`critical` → `crit`; liczbowe w konwencji pino 10/20 → `debug`, 30 → `info`, 40 →
  `warning`, 50 → `error`, 60 → `crit`.
- **FR-003**: Linie kontenerów bez rozpoznawalnego poziomu MUST zachować poziom z priorytetu
  journald, jak dziś.
- **FR-004**: Logi systemowe (`source="system"`) MUST zachować dzisiejsze zachowanie bez zmian.
- **FR-005**: Zestaw etykiet logów MUST pozostać zgodny z
  `specs/3-ansible-agent-baseline/contracts/telemetry-labels.md`; żadnych nowych etykiet.
- **FR-006**: Testy offline (`ansible/tests/offline.sh`) MUST sprawdzać wyrenderowaną konfigurację
  pod kątem nowego ustalania poziomu.
- **FR-007**: Zmiana MUST być sprawdzona na `demo`: linia checkpointu PostgreSQL ma `info`, wymuszony
  błąd SQL ma `error`.
- **FR-008**: Dashboard MUST pozostać bez zmian, chyba że zmienia się zestaw wartości poziomu (w tym
  zakresie się nie zmienia).

### Key Entities

- **Linia logu kontenera**: treść, strumień (stdout/stderr widoczny jako priorytet journald), nazwa
  kontenera (metadane), poziom (etykieta).
- **Poziom**: jedna z wartości `debug`, `info`, `notice`, `warning`, `error`, `crit`.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Na `demo`, w ciągu godziny normalnej pracy bez celowych błędów, co najmniej 95% linii
  kontenera bazy danych ma poziom inny niż `error` (dziś praktycznie 0%).
- **SC-002**: Wymuszony błąd SQL pojawia się w Grafanie z poziomem `error` w ciągu minuty.
- **SC-003**: Zestaw nazw etykiet logów na `demo` jest identyczny przed zmianą i po niej.
- **SC-004**: Testy offline przechodzą, a ich nowe sprawdzenia oblewają, gdy ustalanie poziomu z
  treści zostanie usunięte z konfiguracji.

## Assumptions

- Najwyższy poziom nazywa się `crit`, nie `critical`: tak nazywa go journald w logach systemowych, więc oba
  źródła mają jeden słownik wartości (issue wymieniało `critical`).
- Linie pomocnicze PostgreSQL (`DETAIL`, `HINT`, `STATEMENT`, `CONTEXT`, `LOCATION`) dostają `info`:
  należą do linii głównej, której poziom niesie informację o błędzie; filtr na `error` znajdzie linię
  główną.
- Liczbowe poziomy pino są obsługiwane, bo to częsty domyślny format logów JSON w apkach Node.
- Format linii PostgreSQL to domyślny `log_line_prefix` obrazu, z którego korzysta szablon apki
  (znacznik czasu i pid przed poziomem); inny prefiks oznacza, że linia zostaje przy priorytecie
  journald.
- Po zmianie poziomu z treści nie ma potrzeby zachowania informacji o strumieniu w osobnym polu.
- Rozpoznawanie dotyczy wszystkich kontenerów, nie tylko bazy: format jest na tyle charakterystyczny,
  że nie wymaga listy nazw kontenerów.

## Out of Scope

- Zmiana tego, co i gdzie logują PostgreSQL i WAL-G (`logging_collector`, `log_destination`).
- Logi systemowe (`source="system"`).
- Alerty na poziom `error` (osobny temat: alerty per apka są odłożone).
