# Feature Specification: Usługi apki: compose z bramą, worker, realtime i zaślepka na czas wdrożenia

**Feature Branch**: `issue-11`

**Created**: 2026-12-16

**Status**: Draft

**Input**: Issue #11 - "Usługi apki: compose z bramą, worker (pg-boss), realtime (socket.io) i zaślepka na czas wdrożenia". Apka przestaje być jednym kontenerem: repo apki samo opisuje swoje usługi (strona, zadania w tle, WebSockety), a ops-stack zna tylko jedno wejście. W czasie wdrożenia użytkownik widzi zaślepkę zamiast błędu.

## Clarifications

### Session 2026-12-16

- Q: Szablon nie ma logowania; jak realtime ma rozpoznawać użytkownika? -> A: Wcale. Realtime jest maksymalnie generyczny, bez żadnej warstwy logowania ani sprawdzania sesji; połączenia są anonimowe, a przykład w szablonie wysyła powiadomienie do połączenia, które zleciło zadanie. Uwierzytelnienie dodaje apka sama, jeśli go potrzebuje.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Zadania w tle i crony bez spowalniania strony (Priority: P1)

Jako autor apki chcę zlecać zadania w tle (np. wysyłka maila, generowanie pliku) i ustawiać zadania
cykliczne w kodzie apki, tak żeby ciężkie zadanie nie spowalniało strony, a zadania działały także
przy wyłączonej maszynie z ops-stack.

**Why this priority**: To główna potrzeba, z której wyszło całe issue; bez niej każda apka z
zadaniami w tle musiałaby je wykonywać w procesie strony.

**Independent Test**: W apce z szablonu zlecić zadanie z poziomu strony i zobaczyć jego wykonanie
w logach; ustawić zadanie cykliczne co minutę i zobaczyć, że wykonuje się raz na termin, także po
wyłączeniu maszyny z ops-stack.

**Acceptance Scenarios**:

1. **Given** apka z szablonu, **When** strona zleca zadanie, **Then** zadanie wykonuje się w osobnym
   procesie, a strona odpowiada od razu.
2. **Given** zadanie mocno obciążające procesor w trakcie wykonania, **When** użytkownik otwiera
   stronę, **Then** strona odpowiada w czasie porównywalnym do pracy bez zadania.
3. **Given** zadanie cykliczne i kilka procesów wykonujących zadania, **When** nadchodzi termin,
   **Then** zadanie wykonuje się dokładnie raz.
4. **Given** wyłączona maszyna z ops-stack, **When** nadchodzi termin zadania cyklicznego, **Then**
   zadanie się wykonuje.
5. **Given** proces padający w trakcie zadania, **When** mija limit czasu zadania, **Then** zadanie
   jest ponawiane, a nie gubione.
6. **Given** zmiana ustawienia liczby procesów w panelu, **When** apka się restartuje, **Then**
   działa zadana liczba procesów, bez zmiany w ops-stack.

---

### User Story 2 - Zaślepka w czasie wdrożenia (Priority: P1)

Jako użytkownik apki chcę w czasie aktualizacji zobaczyć czytelną informację "trwa aktualizacja"
zamiast błędu serwera.

**Why this priority**: Nowy sposób wdrażania ma krótką przerwę przy każdym pushu; bez zaślepki ta
przerwa wygląda jak awaria.

**Independent Test**: W trakcie wdrożenia odpytywać adres apki i zobaczyć odpowiedź zaślepki, a po
wdrożeniu znowu apkę.

**Acceptance Scenarios**:

1. **Given** trwające wdrożenie, **When** przeglądarka otwiera adres apki, **Then** widzi stronę
   "trwa aktualizacja" z kodem 503 i informacją, kiedy spróbować ponownie.
2. **Given** zakończone wdrożenie, **When** przeglądarka otwiera adres apki, **Then** widzi apkę, a
   nie zaślepkę (zaślepka nie jest zapamiętywana przez przeglądarkę ani przez Cloudflare).
3. **Given** wyłączona maszyna z ops-stack i zatrzymana apka, **When** ktoś otwiera adres apki,
   **Then** widzi zaślepkę.

---

### User Story 3 - Repo apki decyduje o swoich usługach (Priority: P1)

Jako operator chcę, żeby ops-stack znał tylko jedno wejście do apki, a o tym, jakie usługi ma apka
i jak ruch jest między nie rozdzielany, decydowało wyłącznie repo apki.

**Why this priority**: To warunek, żeby kolejna usługa w apce (worker, WebSockety, cokolwiek
później) nie wymagała zmian w ops-stack.

**Independent Test**: Dodać w repo apki nową usługę za bramą i nową ścieżkę, zrobić push i zobaczyć
ją pod adresem apki bez żadnej zmiany w ops-stack ani w panelu.

**Acceptance Scenarios**:

1. **Given** nowa apka dodana poleceniem z ops-stack, **When** push do `main`, **Then** wszystkie
   usługi z repo apki się wdrażają, a ruch trafia przez jedno wejście.
2. **Given** apka, **When** repo apki dodaje usługę i ścieżkę, **Then** nowa ścieżka działa po pushu
   bez zmian w ops-stack.
3. **Given** dowolna usługa apki, **When** odczytuje połączenie z bazą, **Then** ma je bez
   dodatkowej konfiguracji.
4. **Given** ponowne uruchomienie polecenia dodającego apkę bez zmian, **When** kończy się,
   **Then** nic się nie zmienia.
5. **Given** istniejąca apka `demo` w starym układzie, **When** operator wykonuje opisaną migrację,
   **Then** apka działa w nowym układzie z zachowaną bazą i jej backupami.

---

### User Story 4 - WebSockety w każdej apce (Priority: P2)

Jako autor apki chcę mieć od startu generyczny serwer WebSocket w tej samej domenie, przez który
strona oraz zadania w tle mogą wysyłać powiadomienia do przeglądarki. Szablon nie zawiera logowania
ani sprawdzania sesji.

**Why this priority**: Częsta potrzeba (powiadomienia o zakończonym zadaniu), ale apka bez niej
nadal działa.

**Independent Test**: Otworzyć stronę z szablonu, zlecić zadanie i zobaczyć w przeglądarce
powiadomienie o jego zakończeniu wysłane z procesu zadań.

**Acceptance Scenarios**:

1. **Given** przeglądarka, **When** łączy się z serwerem WebSocket, **Then** połączenie działa bez
   logowania.
2. **Given** zadanie zlecone z karty przeglądarki, **When** proces zadań po jego zakończeniu wysyła
   zdarzenie, **Then** dostaje je ta karta, a inne połączenia nie.
3. **Given** bezczynne połączenie, **When** mija kilka minut, **Then** połączenie nadal działa.
4. **Given** wdrożenie, **When** serwer WebSocket się restartuje, **Then** przeglądarka łączy się
   ponownie sama.

---

### User Story 5 - Widoczność zadań i WebSocketów w Grafanie (Priority: P2)

Jako operator chcę widzieć na dashboardzie apki stan kolejek (ile czeka, od kiedy, ile się nie
udało), wykonanie zadań i liczbę połączeń WebSocket, oraz śledzić drogę od requestu przez zadanie do
powiadomienia, bez dodatkowej konfiguracji per apka.

**Why this priority**: Bez tego zatrzymany proces zadań jest niewidoczny, a połączenia WebSocket
psują obecne panele ruchu HTTP.

**Independent Test**: Na `demo` zatrzymać proces zadań, zlecić zadania i zobaczyć na dashboardzie
rosnący wiek najstarszego czekającego zadania; otworzyć połączenia WebSocket i zobaczyć, że panele
opóźnień HTTP się nie zmieniają.

**Acceptance Scenarios**:

1. **Given** zatrzymany proces zadań i nowe zadania, **When** operator patrzy na dashboard, **Then**
   widzi rosnącą liczbę czekających zadań i wiek najstarszego.
2. **Given** wykonane zadania, **When** operator patrzy na dashboard, **Then** widzi liczbę zadań,
   błędy i czas trwania na kolejkę.
3. **Given** request strony, który zleca zadanie kończące się powiadomieniem, **When** operator
   otwiera trace, **Then** widzi request, zadanie i powiadomienie w jednym śladzie, z rozróżnieniem
   usług.
4. **Given** otwarte długie połączenia WebSocket, **When** operator patrzy na panele HTTP, **Then**
   percentyle opóźnień i najwolniejsze ścieżki ich nie uwzględniają.
5. **Given** apka bez kolejek, **When** operator patrzy na dashboard, **Then** panele zadań są puste,
   bez błędów.

---

### User Story 6 - Dokumentacja z diagramami (Priority: P3)

Jako czytelnik repozytorium chcę z README zrozumieć układ usług apki, przepływ zadań, zadania
cykliczne, skalowanie, WebSockety i wdrożenie z zaślepką, na diagramach.

**Why this priority**: Układ jest nowy i nieoczywisty; bez diagramów trudno go przekazać.

**Independent Test**: Otworzyć README na GitHubie i zobaczyć wyrenderowane diagramy pokrywające te
tematy, zgodne z kodem.

**Acceptance Scenarios**:

1. **Given** README, **When** czytelnik otwiera sekcje architektury, wdrożenia i observability,
   **Then** diagramy pokazują bramę i usługi apki.
2. **Given** README, **When** czytelnik szuka, co wie Coolify, a co tylko repo apki, **Then**
   znajduje to na diagramie.

---

### Edge Cases

- Wdrożenie wypada dokładnie w terminie zadania cyklicznego: zachowanie biblioteki kolejek jest
  sprawdzone i opisane; zadania w szablonie nadrabiają pominięte uruchomienie.
- Nowa wersja nie przechodzi kontroli stanu: zaślepka zostaje widoczna, a operator widzi błąd
  wdrożenia w panelu; nie ma automatycznego powrotu do starej wersji (świadomy koszt braku
  wdrożeń bez przestoju).
- Proces zadań padnie: cały kontener zadań jest restartowany, zadania w trakcie są ponawiane po
  limicie czasu.
- Repo apki ustawia repliki usługi w pliku usług: wdrożenie odrzucone przez Coolify; kontrakt
  mówi, jak skalować zamiast tego.
- Apka przeniesiona spoza szablonu nie ma workera ani realtime: działa, a panele są puste.
- Apka nie zamyka zadań na SIGTERM w limicie czasu: zadanie jest ponawiane później.
- Zmienne apki trafiają do wszystkich usług, także tych, które ich nie potrzebują (np. brama):
  świadomy kompromis zapisany w ADR.
- Zdarzenie WebSocket z procesu zadań, gdy serwer WebSocket nie działa: zdarzenie przepada, nie
  blokuje zadania.
- Cron i limity połączeń z bazą: wszystkie usługi razem mieszczą się w limicie połączeń bazy.

## Requirements *(mandatory)*

### Functional Requirements

**Przebieg ops-stack i kontrakt**

- **FR-001**: Polecenie dodające apkę MUST zakładać ją w Coolify jako aplikację opisaną plikiem
  usług z repo apki, z domeną i kontrolą stanu przypiętymi tylko do usługi `web` na porcie 3000.
- **FR-002**: ops-stack MUST NOT znać żadnej usługi apki poza `web` (ani nazw, ani ścieżek, ani
  liczby procesów).
- **FR-003**: Baza danych MUST zostać osobnym zasobem, z backupami i monitoringiem bez zmian.
- **FR-004**: Każda usługa apki MUST mieć dostęp do zmiennych apki, w tym połączenia z bazą, bez
  konfiguracji per usługa.
- **FR-005**: Polecenie MUST zachować obecne gwarancje: sprawdza wszystko przed pierwszym zapisem,
  niczego nie usuwa, powtórzone bez zmian nic nie zmienia.
- **FR-006**: Migracja istniejącej apki ze starego układu MUST być opisana krok po kroku i
  sprawdzona na `demo`, z zachowaniem bazy i ciągłości backupów.
- **FR-007**: Kontrakt apki MUST opisywać: obowiązkową usługę `web` (port 3000, oba endpointy
  stanu, nie root), brak domen i portów na hoście dla pozostałych usług, jedną usługę uruchamiającą
  migracje, przerwę przy wdrożeniu i zaślepkę, zadania w tle w bazie zamiast harmonogramu Coolify,
  sposób skalowania bez replik, małe pule połączeń z bazą.

**Zaślepka**

- **FR-010**: Każdy VPS apki MUST odpowiadać zaślepką, gdy apka nie działa: HTTP 503, informacja o
  ponownej próbie, bez zapamiętywania, bez zasobów zewnętrznych.
- **FR-011**: Zaślepka MUST działać bez maszyny z ops-stack i MUST NOT przesłaniać działającej apki.

**Szablon apki**

- **FR-020**: Szablon MUST zawierać od startu usługi: brama (`web`), strona (`next`), zadania
  (`worker`) i WebSockety (`realtime`), wszystkie z jednego obrazu, bez przełączników wyłączania.
- **FR-021**: Brama MUST kierować `/socket.io` do `realtime`, resztę do `next`, przekazywać adres
  klienta, działać bez roota i nie dublować access logu.
- **FR-022**: Zadania i zadania cykliczne MUST być przechowywane w bazie apki (pg-boss), zdefiniowane
  w jednym miejscu w kodzie (nazwa, równoległość, obsługa, opcjonalny harmonogram).
- **FR-023**: Zadanie cykliczne MUST wykonywać się raz na termin niezależnie od liczby procesów.
- **FR-024**: Liczba procesów zadań MUST być ustawiana zmiennymi (minimum i maksimum) w panelu;
  opcjonalny autoskaler dobiera liczbę procesów do długości kolejki w tych granicach, domyślnie
  wyłączony.
- **FR-025**: Padnięcie procesu zadań MUST restartować kontener zadań; SIGTERM MUST dać procesom
  szansę dokończyć bieżące zadania.
- **FR-026**: Serwer WebSocket MUST być generyczny: bez logowania i sprawdzania sesji, połączenia
  anonimowe; MUST przyjmować zdarzenia od strony i procesu zadań przez bazę i umieć wysłać zdarzenie
  do jednego połączenia, grupy albo wszystkich; MUST odrzucać połączenia z obcym `Origin`.
- **FR-027**: Szablon MUST zawierać przykładowe zadanie, zadanie cykliczne i powiadomienie WebSocket
  o zakończeniu zadania.
- **FR-028**: Wspólne CI MUST sprawdzać plik usług (poprawny, zawiera `web`) i kontrakt przez bramę
  (oba endpointy, nie root, brak bazy, zatrzymana baza).

**Observability**

- **FR-030**: Logi wszystkich usług MUST trafiać do Grafany z etykietą apki, jak dziś.
- **FR-031**: Proces zadań MUST logować jeden wiersz na zakończone zadanie (kolejka, wynik, czas
  trwania, poziom), bez danych zadania; serwer WebSocket MUST logować połączenia, rozłączenia i co
  minutę stan, bez danych użytkownika.
- **FR-032**: Ślady MUST obejmować zadania i zdarzenia WebSocket, łączyć je z requestem, który je
  zlecił, i rozróżniać usługi.
- **FR-033**: Stan kolejek MUST być odczytywany z bazy (działa także przy zatrzymanym procesie
  zadań): liczba zadań w każdym stanie, wiek najstarszego czekającego, nieudane w ostatniej godzinie;
  tylko liczby, bez danych zadań; pusty wynik w apce bez kolejek; łączna liczba serii w limicie.
- **FR-034**: Dashboard MUST mieć panele zadań i WebSocketów, puste bez błędów w apkach bez nich.
- **FR-035**: Panele ruchu HTTP MUST pomijać połączenia WebSocket.

**Dokumentacja**

- **FR-040**: README MUST mieć zaktualizowane diagramy (architektura, wdrożenie, observability) z
  bramą i usługami oraz nowe diagramy: usługi apki, konsument, zadanie cykliczne, skalowanie,
  WebSockety, wdrożenie z zaślepką; plus zrzuty nowych paneli.
- **FR-041**: Decyzje MUST być zapisane w nowym ADR (plik usług zamiast wdrożeń bez przestoju,
  brama w apce, zadania w bazie, zmienne we wszystkich usługach); `SETUP.md`, `APP_CONTRACT.md`,
  `CHANGELOG.md` i `NOTES.md` zaktualizowane.

### Key Entities

- **Usługa apki**: kontener zdefiniowany w repo apki; `web` jest jedyną znaną ops-stack.
- **Zadanie**: wiersz w bazie apki z kolejką, stanem (czeka, w trakcie, ponawiane, zakończone,
  nieudane) i danymi; dane nigdy nie trafiają do telemetrii.
- **Harmonogram**: zadanie cykliczne zapisane w bazie apki, tworzące jedno zadanie na termin.
- **Statystyki kolejek**: same liczby na kolejkę i stan, odczytywane przez rolę monitoringu.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Dodanie nowej usługi lub ścieżki w apce wymaga zero zmian w ops-stack i w panelu.
- **SC-002**: Przy zadaniu zajmującym procesor w 100% strona odpowiada najwyżej o 20% wolniej niż
  bez zadania (mediana, na `demo`).
- **SC-003**: Zadanie cykliczne co minutę przez 30 minut przy 3 procesach: 30 wykonań, żadnego
  podwójnego.
- **SC-004**: W trakcie wdrożenia 100% odpowiedzi pod adresem apki to apka albo zaślepka, nigdy
  błąd 502 lub 404.
- **SC-005**: Zatrzymany proces zadań jest widoczny na dashboardzie w ciągu 2 minut.
- **SC-006**: Bezczynne połączenie WebSocket utrzymuje się co najmniej 10 minut; po wdrożeniu
  przeglądarka łączy się ponownie w ciągu 30 sekund od powrotu apki.
- **SC-007**: Liczba serii metryk apki `demo` pozostaje poniżej 1000.
- **SC-008**: Przerwa przy wdrożeniu `demo` bez migracji trwa poniżej 60 sekund.

## Assumptions

- Przerwa przy każdym wdrożeniu jest akceptowana (monolit na jednym VPS-ie); Coolify przy pliku
  usług nie robi wdrożeń bez przestoju.
- Coolify 4.7.10: odrzuca repliki w pliku usług, przekazuje zmienne apki wszystkim usługom,
  podłącza je do sieci bazy (sprawdzone w kodzie źródłowym).
- Wersja pg-boss zostanie wybrana i przypięta w planie; jej zachowanie przy zadaniach cyklicznych i
  wygasaniu zadań sprawdzone na `demo`.
- Redis, RabbitMQ, skalowanie WebSocketów na wiele procesów, przyjmowanie metryk od apek, wiele
  VPS-ów i alerty są poza zakresem.
- Poziomy logów ze stderr (issue #3) to osobna praca; dotyczy też nowych usług.
- Zmiany w `rootsher/app-template` (osobne repo) i w ops-stack są częścią tej pracy; `demo` jest
  środowiskiem testowym.
