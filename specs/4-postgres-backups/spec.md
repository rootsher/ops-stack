# Feature Specification: Backupy Postgres apek (PITR + LTR) i zdalny stan Terraform

**Feature Branch**: `issue-4`

**Created**: 2026-10-08

**Status**: Draft

**Input**: Issue #4 - "Backupy Postgres PITR + LTR na Backblaze B2". Apki mają samodzielnie wykonywać backupy swojej bazy do magazynu poza Hetznerem, niezależnie od dostępności `ops-stack`. Przy okazji, jako pierwszy krok, stan Terraform trafia do B2, bo dziś leży tylko na dysku PC.

## Clarifications

### Session 2026-10-08

- Q: Jak długo trzymać backupy baz apek? -> A: Odtwarzanie do chwili z ostatnich 14 dni; tygodniowe pełne zrzuty przez 12 miesięcy.
- Q: Czy apka ma dalej łączyć się z bazą jako superuser? -> A: Nie; dostaje osobną zwykłą rolę, właściciela swojej bazy.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Stan Terraform przetrwa awarię PC (Priority: P1)

Jako operator chcę trzymać stan Terraform w prywatnym, wersjonowanym magazynie, żeby utrata dysku PC nie
odebrała mi kontroli nad serwerami.

**Why this priority**: Stan nie ma dziś żadnej kopii, a dalsze kroki zapiszą w nim sekrety kluczy apek.

**Independent Test**: Przenieść stan, uruchomić `plan`, a potem odczytać poprzednią wersję stanu z magazynu.

**Acceptance Scenarios**:

1. **Given** lokalny stan obejmujący działające serwery, **When** operator przenosi go do B2, **Then** `plan`
   nie pokazuje żadnych zmian.
2. **Given** stan w B2 po co najmniej dwóch zapisach, **When** operator potrzebuje poprzedniej wersji, **Then**
   odzyskuje ją według opisanych kroków.
3. **Given** nowy PC bez lokalnego stanu, **When** operator poda klucz do stanu, **Then** Terraform widzi
   istniejące serwery bez importowania.

---

### User Story 2 - Odtworzenie bazy do wybranej chwili (Priority: P1)

Jako operator chcę odtworzyć bazę apki do wybranej minuty, żeby cofnąć skutki błędu apki, migracji albo
awarii serwera.

**Why this priority**: To główny cel issue; bez niego do apek nie można wpuścić prawdziwych danych.

**Independent Test**: Na `demo` zapisać dane, zanotować czas, usunąć je i odtworzyć bazę sprzed usunięcia.

**Acceptance Scenarios**:

1. **Given** działająca baza z backupem, **When** apka zapisuje dane, **Then** zmiany trafiają do B2 na bieżąco,
   bez udziału `ops-stack`.
2. **Given** dane usunięte o znanej godzinie, **When** operator odtwarza bazę do chwili tuż przed usunięciem,
   **Then** dane są obecne, a późniejszych zmian nie ma.
3. **Given** utracony VPS, **When** operator stawia nowy, **Then** odtwarza bazę z samego B2 i danych z
   KeePassXC.

---

### User Story 3 - Długoterminowe kopie (Priority: P2)

Jako operator chcę mieć okresowe pełne zrzuty bazy trzymane długo, żeby sięgnąć do danych starszych niż okno
odtwarzania do chwili.

**Why this priority**: Chroni przed błędem zauważonym po tygodniach i nie zależy od mechanizmu z historii 2.

**Independent Test**: Uruchomić zrzut, sprawdzić go w B2 i odtworzyć do pustej bazy.

**Acceptance Scenarios**:

1. **Given** działająca baza, **When** mija tydzień, **Then** w B2 pojawia się nowy pełny zrzut.
2. **Given** zrzut starszy niż 12 miesięcy, **When** mija termin, **Then** znika on bez udziału VPS i PC.

---

### User Story 4 - Przejęty VPS nie niszczy backupów (Priority: P1)

Jako operator chcę, żeby ktoś z pełną kontrolą nad VPS-em apki nie mógł trwale skasować jej backupów ani
dosięgnąć innych danych.

**Why this priority**: Bez tego włamanie na serwer oznacza utratę zarówno bazy, jak i kopii.

**Independent Test**: Kluczem z VPS-a spróbować trwale usunąć lub nadpisać kopię oraz wylistować inne buckety.

**Acceptance Scenarios**:

1. **Given** klucz z VPS-a `demo`, **When** ktoś próbuje trwale usunąć wersję pliku kopii, **Then** dostaje odmowę.
2. **Given** ten sam klucz, **When** ktoś nadpisze lub ukryje plik, **Then** operator odzyskuje poprzednią wersję.
3. **Given** ten sam klucz, **When** ktoś sięga do bucketa innej apki, `example-ops-stack` albo stanu Terraform,
   **Then** dostaje odmowę.

---

### User Story 5 - Nowa apka dostaje backup bez ręcznej pracy (Priority: P2)

Jako operator chcę, żeby bucket, klucz i konfiguracja powstawały tymi samymi poleceniami co VPS i baseline.

**Why this priority**: Ręczny krok przy każdej apce prędzej czy później zostanie pominięty.

**Independent Test**: Przejść ścieżkę nowej apki i sprawdzić, że pierwsza kopia jest w B2.

**Acceptance Scenarios**:

1. **Given** nowy wpis apki, **When** operator wykona dotychczasowe kroki z `SETUP.md`, **Then** backup działa bez
   klikania w panelu B2.
2. **Given** działający backup, **When** operator powtórzy przebieg, **Then** nic się nie zmienia, a baza nie jest
   restartowana.

### Edge Cases

- B2 niedostępne przez pewien czas: baza działa dalej, zaległości zostają dosłane, a dysk nie zapełnia się bez
  widocznego ostrzeżenia.
- Backup przestaje działać (zły klucz, błąd programu): widać to w telemetrii VPS-a, nie dopiero przy odtwarzaniu.
- Apka próbuje wykonać polecenie systemowe lub zmienić ustawienia archiwizacji przez bazę: odmowa.
- Nowy deploy apki lub restart bazy przez Coolify: archiwizacja działa dalej.
- VPS bez bazy (baseline przed `new-app.yml`): przebieg kończy się poprawnie, a backup włącza się później.
- VPS odtworzony pod tą samą nazwą z pustą bazą: nowe kopie nie nadpisują ani nie mieszają się ze starymi.
- Dwa równoległe uruchomienia Terraform: opisane, czy są blokowane.

## Requirements *(mandatory)*

### Functional Requirements

**Stan Terraform**

- **FR-001**: Stan Terraform MUST leżeć w osobnym prywatnym buckecie B2 (EU Central) z wersjonowaniem i MUST zostać
  przeniesiony przed utworzeniem pierwszego klucza apki.
- **FR-002**: Klucz do stanu MUST być osobny, ograniczony do tego bucketa, trzymany poza repo i czytelny dla operatora
  bez `sudo`.
- **FR-003**: Działanie blokady stanu w B2 MUST zostać sprawdzone, a wynik opisany w `terraform/NOTES.md`.

**Zasoby w B2**

- **FR-004**: Każda apka MUST mieć własny prywatny bucket i własny klucz, tworzone razem z jej VPS-em.
- **FR-005**: Klucz z VPS-a MUST działać tylko w buckecie swojej apki i MUST NOT pozwalać na trwałe usunięcie kopii ani
  na zmianę ustawień bucketa.
- **FR-006**: Tworzenie bucketów i kluczy MUST używać osobnego klucza, zakładanego ręcznie i nieobecnego na VPS-ach.
- **FR-007**: Stare kopie MUST znikać według retencji egzekwowanej poza VPS-em: dane PITR po wyjściu z okna 14 dni,
  zrzuty LTR po 12 miesiącach.

**Backup**

- **FR-008**: Zmiany w bazie MUST być ciągle archiwizowane do B2, a okresowa kopia bazowa MUST pozwalać na odtworzenie
  do dowolnej chwili z ostatnich 14 dni.
- **FR-009**: Niezależny od PITR pełny zrzut bazy MUST powstawać co tydzień i być przechowywany 12 miesięcy.
- **FR-010**: Harmonogram i cała praca backupu MUST działać na VPS-ie apki. Wyłączony `ops-stack` MUST NOT wpływać na
  backup ani jego retencję.
- **FR-011**: Kopie MUST być zaszyfrowane przed wysłaniem, a klucz odszyfrowujący MUST być dostępny poza VPS-em i PC.
- **FR-012**: Niedziałający backup MUST być widoczny w istniejącej telemetrii apki. Alerty są poza zakresem.
- **FR-013**: Sekrety MUST NOT trafiać do repo, logów, wyjścia poleceń ani listy procesów.
- **FR-014**: Wdrożenie backupu MUST być powtarzalne i bezpieczne dla istniejącej apki.

**Odtwarzanie i dokumentacja**

- **FR-015**: Procedura odtworzenia (do chwili i z długoterminowego zrzutu) MUST być opisana i co najmniej raz wykonana na
  `demo`, z zapisanym wynikiem.
- **FR-016**: `SETUP.md` MUST opisywać nowe klucze i nową ścieżkę odtworzenia; znikają uwaga o braku kopii stanu i krok z
  `terraform import`. `APP_CONTRACT.md` MUST przestać odradzać przenoszenie apek z powodu braku backupów.
- **FR-017**: Apka MUST łączyć się z bazą zwykłą rolą bez uprawnień superusera, która jest właścicielem bazy apki.
  Migracje apki MUST działać z tą rolą, a apka MUST NOT mieć dostępu do kluczy backupu przez bazę.

**Poza zakresem**: automatyczny audyt backupów z `ops-stack`, automatyczne próby odtworzenia, alerty, kopia bazy Coolify.

### Key Entities

- **Stan Terraform**: opis zasobów z sekretami kluczy apek; bucket `example-terraform-state`.
- **Bucket apki**: `example-app-<nazwa>`; zawiera kopie jednej bazy.
- **Klucz apki**: dostęp VPS-a do własnego bucketa.
- **Kopia bazowa i dziennik zmian**: razem pozwalają odtworzyć bazę do chwili.
- **Długoterminowy zrzut**: samodzielna pełna kopia bazy.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Po przeniesieniu stanu `plan` pokazuje 0 zmian.
- **SC-002**: Przy nagłej utracie VPS-a ginie najwyżej 5 minut zapisanych danych.
- **SC-003**: Odtworzenie bazy `demo` do wybranej chwili zwraca 100% danych sprzed tej chwili i 0 zmian późniejszych.
- **SC-004**: Odtworzenie małej bazy zajmuje operatorowi mniej niż 30 minut według samej dokumentacji.
- **SC-005**: Kopie i zrzuty powstają mimo zatrzymanego `ops-stack`.
- **SC-006**: Próby trwałego usunięcia kopii i wejścia do cudzych bucketów kluczem z VPS-a kończą się w 100% odmową.
- **SC-007**: Powtórny przebieg bez zmian konfiguracji powoduje 0 restartów bazy.

## Assumptions

- Dane `demo` można skasować, więc na niej odbywają się próby i ewentualne odtworzenie bazy od nowa.
- Jedna apka to jeden VPS i jedna baza PostgreSQL 18 uruchamiana przez Coolify.
- Retencja jest taka sama dla wszystkich apek.
- Operator ręcznie zakłada w B2 bucket stanu i dwa klucze (do stanu i dla Terraform).
- Kopiowane są dane bazy, nie pliki na dysku kontenera apki.
