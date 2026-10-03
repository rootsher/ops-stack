# Feature Specification: Szablon apki i dodawanie nowej apki jednym poleceniem

**Feature Branch**: `issue-9`

**Created**: 2026-10-08

**Status**: Draft

**Input**: Issue #9 - "app-template: szablon repo dla apek + skrypt dodawania nowej apki". Nowe apki (`app-<nazwa>`) mają powstawać z gotowego szablonu (Next.js + React + Node + Postgres), a nie od zera. Wspólna konfiguracja serwerów zostaje w `ops-stack`.

## Clarifications

### Session 2026-10-08

- Q: Czy push do `main` wdraża od razu, czy dopiero po zielonym CI? -> A: Od razu, przez webhook; CI działa równolegle i nie blokuje wdrożenia.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Gotowy szablon apki (Priority: P1)

Jako operator chcę mieć repozytorium-szablon z działającą, minimalną apką (strona, serwer, baza
danych, kontrola stanu), żeby nową apkę zaczynać od funkcji, a nie od konfiguracji.

**Why this priority**: Bez szablonu nie ma czego wdrażać; reszta historii z niego korzysta.

**Independent Test**: Utworzyć repozytorium z szablonu, uruchomić je lokalnie według README i
zobaczyć stronę oraz poprawny stan zdrowia razem z bazą.

**Acceptance Scenarios**:

1. **Given** świeża kopia szablonu, **When** operator wykonuje kroki z README, **Then** apka działa
   lokalnie z bazą danych, a endpoint health zgłasza stan poprawny.
2. **Given** działająca apka, **When** baza przestaje odpowiadać, **Then** apka nadal działa jako
   proces, a jej stan pokazuje problem z bazą.
3. **Given** nowa wersja ze zmianą schematu bazy, **When** zostaje wdrożona, **Then** schemat jest
   aktualizowany automatycznie, zanim nowa wersja przyjmie ruch.

---

### User Story 2 - Nowa apka jednym poleceniem (Priority: P1)

Jako operator, mając już VPS z baseline'em, chcę jednym poleceniem z nazwą apki dostać
repozytorium, adres, bazę i wdrożoną apkę.

**Why this priority**: To główny cel issue: koniec ręcznych kroków w trzech panelach.

**Independent Test**: Uruchomić polecenie dla nowej nazwy i otworzyć
`https://<nazwa>-app.example.com`, a potem zrobić push do `main`.

**Acceptance Scenarios**:

1. **Given** VPS apki w Coolify i brak repozytorium, **When** operator uruchamia polecenie z nazwą
   apki, **Then** apka odpowiada pod `https://<nazwa>-app.example.com` bez dalszych kroków.
2. **Given** dodana apka, **When** operator robi push do `main`, **Then** nowa wersja wdraża się bez
   żadnej ręcznej konfiguracji.
3. **Given** polecenie przerwane w połowie, **When** operator uruchamia je ponownie, **Then** praca
   zostaje dokończona bez duplikatów.

---

### User Story 3 - Wspólne CI w jednym miejscu (Priority: P2)

Jako operator chcę zmieniać sposób budowania i testowania raz, żeby zmiana zadziałała we wszystkich
apkach bez edycji ich repozytoriów.

**Why this priority**: Szablon jest tylko kopiowany, więc wspólna logika w nim by się rozjechała.

**Independent Test**: Zmienić wspólne CI i uruchomić je w istniejącej apce bez commita w jej repo.

**Acceptance Scenarios**:

1. **Given** apka z szablonu, **When** operator robi push lub PR, **Then** uruchamiają się build i
   testy, także z prawdziwą bazą danych.
2. **Given** zmiana wspólnego CI, **When** w apce rusza kolejny przebieg, **Then** używa on nowej
   wersji bez edycji repozytorium apki.

---

### User Story 4 - `app-demo` na szablonie (Priority: P2)

Jako operator chcę, żeby `app-demo` działał na szablonie, żeby cała ścieżka była sprawdzona na
prawdziwym serwerze, a #4 miało prawdziwą bazę do backupu.

**Why this priority**: Dowodzi całości i odblokowuje backupy.

**Independent Test**: Otworzyć `https://demo-app.example.com` i jego endpoint health.

**Acceptance Scenarios**:

1. **Given** obecny statyczny `app-demo`, **When** przejście się zakończy, **Then** pod tym samym
   adresem działa apka z szablonu z bazą danych.

### Edge Cases

- Nieprawidłowa nazwa apki albo brak jej serwera w Coolify: czytelny błąd, zanim cokolwiek powstanie.
- Brak lub wygaśnięcie tokenu Cloudflare, Coolify albo logowania do GitHuba: czytelny błąd przed
  zmianami.
- Repozytorium albo rekord DNS już istnieje, ale wskazuje na coś innego: polecenie odmawia i niczego
  nie nadpisuje.
- Pierwszy deploy się nie udaje: polecenie kończy się błędem i wskazuje, gdzie są logi.
- Nowa wersja nie przechodzi kontroli stanu: poprzednia wersja działa dalej.
- Czerwone CI na `main`: wdrożenie i tak rusza; kod sprawdza się wcześniej, na PR.
- Wyłączony `ops-stack`: wdrożone apki i ich bazy działają bez zmian.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: MUST istnieć repozytorium `app-template`, oznaczone na GitHubie jako szablon, z
  minimalną działającą apką: Next.js, React, Node, Postgres, plik budowania obrazu, testy i README.
- **FR-002**: Apka z szablonu MUST mieć endpoint health dla kontroli stanu przy wdrożeniu oraz sposób
  sprawdzenia połączenia z bazą. Odpowiedzi MUST NOT ujawniać szczegółów błędów ani konfiguracji.
- **FR-003**: Zmiany schematu bazy MUST być trzymane w repozytorium apki i stosowane automatycznie
  przy wdrożeniu; nieudana zmiana MUST zatrzymać wdrożenie, a nie działającą wersję.
- **FR-004**: Baza apki MUST działać na VPS tej apki i MUST NOT być dostępna z internetu.
- **FR-005**: Apka MUST działać w kontenerze bez uprawnień roota.
- **FR-006**: Build i testy MUST być zdefiniowane w jednym miejscu; repozytoria apek zawierają tylko
  odwołanie do niego.
- **FR-007**: `ops-stack` MUST udostępniać jedno polecenie, którego jedynym wymaganym parametrem jest
  nazwa apki, tworzące: prywatne repozytorium z szablonu, rekord DNS `<nazwa>-app.example.com`
  przez proxy Cloudflare, bazę i aplikację w Coolify na serwerze tej apki, klucz deploy tylko do
  odczytu oraz webhook z losowym sekretem.
- **FR-008**: Polecenie MUST zakończyć się sukcesem dopiero, gdy apka odpowiada pod swoim adresem.
- **FR-009**: Ponowne uruchomienie polecenia MUST NOT tworzyć duplikatów ani zmieniać gotowych
  elementów; brakujące MUST uzupełnić.
- **FR-010**: Polecenie MUST sprawdzić nazwę, dostępy i serwer, zanim cokolwiek utworzy, i MUST NOT
  nadpisywać istniejących zasobów, które nie należą do tej apki.
- **FR-011**: Sekrety MUST NOT trafiać do repozytoriów, wyjścia polecenia ani listy procesów. Klucz
  deploy i sekret webhooka MUST być inne dla każdej apki.
- **FR-012**: Push do `main` MUST wyzwalać wdrożenie od razu, przez webhook, bez ręcznej konfiguracji i bez
  czekania na wynik CI.
- **FR-013**: `app-demo` MUST działać na szablonie pod dotychczasowym adresem.
- **FR-014**: Poza zakresem: tworzenie VPS i jego baseline (#1, #3), backupy (#4), telemetria (#5),
  przenoszenie zmian szablonu do istniejących apek, usuwanie apek, własne domeny apek.

### Key Entities

- **Szablon**: repozytorium, z którego kopiowane są nowe apki.
- **Wspólne CI**: jedna definicja builda i testów, do której odwołują się apki.
- **Apka**: nazwa, repozytorium `app-<nazwa>`, adres, serwer, aplikacja i baza w Coolify.
- **Dostępy apki**: klucz deploy i sekret webhooka, osobne dla każdej apki.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Od polecenia do odpowiadającej apki mija mniej niż 15 minut, przy zerowej liczbie
  ręcznych kroków w panelach.
- **SC-002**: Push do `main` jest widoczny pod adresem apki w ciągu 10 minut.
- **SC-003**: Drugie uruchomienie polecenia dla gotowej apki tworzy 0 nowych zasobów.
- **SC-004**: Zmiana wspólnego CI wymaga edycji 0 repozytoriów apek.
- **SC-005**: Liczba portów bazy dostępnych z internetu wynosi 0.

## Assumptions

- VPS apki istnieje i przeszedł baseline z #3, więc jest w Coolify serwerem o nazwie apki.
- Apki są prywatnymi repozytoriami na koncie `rootsher`.
- Polecenie uruchamia operator na maszynie `ops-stack`; działające apki od niej nie zależą.
- Operator jednorazowo tworzy token Cloudflare ograniczony do rekordów DNS domeny `example.com`.
- `app-demo` nie ma danych do zachowania.
- Szablon nie zawiera logowania użytkowników ani biblioteki komponentów; dodają je konkretne apki.
