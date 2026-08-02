# Feature Specification: Coolify lokalnie w ops-stack + publiczny endpoint na webhooki z GitHub

**Feature Branch**: `issue-2`

**Created**: 2026-08-03

**Status**: Draft

**Input**: Issue #2 - "Coolify lokalnie w ops-stack + Cloudflare Tunnel na webhooki z GitHub". Wydawanie (CD) apek ma się odbywać przez Coolify odpalony lokalnie jako część `ops-stack`, ale GitHub potrzebuje publicznie dostępnego endpointu do webhooków, a `ops-stack` stoi za NAT-em bez otwartych portów.

## Clarifications

### Session 2026-08-03

- Q: Jakiej domeny w Cloudflare użyć dla publicznego adresu Coolify? -> A: Operator jeszcze jej nie ma, kupi lub przeniesie. Domena jest parametrem konfiguracji, a test end-to-end czeka na jej zakup.
- Q: Co ma być dostępne pod publicznym adresem? -> A: Tylko webhooki idą tunelem; panel Coolify jest na razie dostępny wyłącznie pod adresem lokalnym.
- Q: Gdzie wdrażać aplikację testową? -> A: Na VPS utworzonym przez Terraform z issue #1, nie na maszynie `ops-stack`.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Uruchomienie orkiestratora wdrożeń na własnej maszynie (Priority: P1)

Jako operator `ops-stack` chcę uruchomić i zatrzymać Coolify na swojej maszynie na podstawie
konfiguracji z repozytorium, tak żeby mieć jedno miejsce do wydawania wszystkich apek.

**Why this priority**: Bez działającego orkiestratora nie ma czego wystawiać ani czym wdrażać.

**Independent Test**: Uruchomić Coolify według instrukcji z repo, zalogować się lokalnie do
panelu, zatrzymać go i uruchomić ponownie - konfiguracja i dane pozostają.

**Acceptance Scenarios**:

1. **Given** maszyna ze spełnionymi wymaganiami wstępnymi, **When** operator wykonuje
   udokumentowane kroki uruchomienia, **Then** panel Coolify odpowiada lokalnie i można się
   do niego zalogować.
2. **Given** skonfigurowany Coolify, **When** operator go zatrzymuje i uruchamia ponownie,
   **Then** wcześniejsza konfiguracja jest zachowana.
3. **Given** działający Coolify, **When** inne urządzenie w sieci domowej próbuje połączyć się
   bezpośrednio z jego portami, **Then** połączenie się nie udaje.

---

### User Story 2 - Push do GitHuba wyzwala deploy (Priority: P1)

Jako operator chcę, żeby push do repozytorium apki wyzwalał deploy w lokalnym Coolify bez
otwierania portów w sieci domowej.

**Why this priority**: To główny cel issue.

**Independent Test**: Wypchnąć commit do przykładowego repo i sprawdzić, że GitHub pokazuje
dostarczony webhook, a Coolify zakończony deploy tego commita.

**Acceptance Scenarios**:

1. **Given** działający Coolify i tunel oraz przykładowe repo z webhookiem, **When** operator
   wypycha commit na śledzony branch, **Then** webhook dociera do Coolify i deploy tego
   commita startuje bez ręcznej akcji.
2. **Given** działający tunel, **When** sprawdzana jest konfiguracja routera i zapory,
   **Then** nie ma żadnego portu otwartego na potrzeby tej funkcji.

---

### User Story 3 - Fałszywe webhooki są odrzucane (Priority: P1)

Jako operator chcę mieć pewność, że żądanie bez poprawnego sekretu nie wyzwoli deployu, skoro
endpoint jest dostępny dla całego internetu.

**Why this priority**: Publiczny endpoint wyzwalający wdrożenia bez weryfikacji nadawcy byłby
zdalnym wejściem do produkcji.

**Independent Test**: Wysłać na publiczny URL żądanie bez podpisu, z błędnym podpisem i z
poprawnym - tylko ostatnie wyzwala deploy.

**Acceptance Scenarios**:

1. **Given** publiczny endpoint, **When** przychodzi webhook bez podpisu lub z błędnym
   podpisem, **Then** żaden deploy nie powstaje.
2. **Given** publiczny endpoint, **When** przychodzi ten sam webhook z poprawnym podpisem,
   **Then** deploy powstaje.
3. **Given** publiczny endpoint, **When** ktoś otwiera stronę główną, logowanie lub API Coolify,
   **Then** dostaje 404.

---

### User Story 4 - Wyłączenie ops-stack nie rusza działających apek (Priority: P2)

Jako operator chcę móc wyłączyć tunel, Coolify albo cały komputer bez wpływu na już wdrożone
apki.

**Why this priority**: To podstawowe ograniczenie architektury `ops-stack`; tu wymaga głównie
potwierdzenia.

**Independent Test**: Przy działającej aplikacji testowej wyłączyć tunel i Coolify, a następnie
sprawdzić, że aplikacja nadal odpowiada, a nowy push nie powoduje deployu.

**Acceptance Scenarios**:

1. **Given** wdrożona aplikacja testowa, **When** tunel i Coolify zostają wyłączone, **Then**
   aplikacja nadal odpowiada na żądania.
2. **Given** wyłączony tunel, **When** operator wypycha commit, **Then** deploy nie następuje,
   a po przywróceniu tunelu można go wyzwolić (ponowne dostarczenie webhooka lub ręcznie).

### Edge Cases

- Brak sekretu tunelu lub sekretów Coolify: uruchomienie ma się zakończyć czytelnym błędem,
  a nie startem z pustą lub domyślną wartością.
- Webhook wysłany, gdy `ops-stack` był wyłączony: nie zostanie dostarczony automatycznie
  później; instrukcja ma opisywać, jak go ponowić.
- Pierwsze uruchomienie Coolify, zanim powstanie konto administratora: rejestracja jest
  możliwa tylko lokalnie, bo panel nigdy nie jest wystawiony przez tunel.
- Tunel działa, a Coolify nie: nadawca dostaje błąd, nic innego na maszynie nie jest wystawione.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST pozwalać uruchomić i zatrzymać Coolify lokalnie na podstawie
  konfiguracji przechowywanej w repozytorium, z przypiętymi wersjami.
- **FR-002**: System MUST zachowywać dane Coolify między restartami.
- **FR-003**: System MUST udostępniać porty Coolify wyłącznie na interfejsie lokalnym maszyny;
  jedyną drogą z zewnątrz jest tunel.
- **FR-004**: System MUST wystawiać stały publiczny adres HTTPS prowadzący przez Cloudflare
  Tunnel do lokalnego Coolify, bez otwierania portów w sieci domowej. Nazwa hosta MUST być
  parametrem konfiguracji, bez wartości wpisanej na stałe w repozytorium.
- **FR-005**: Publiczny adres MUST udostępniać wyłącznie ścieżki webhooków; każda inna ścieżka
  (w tym panel, logowanie i API Coolify) MUST zwracać 404. Panel jest dostępny tylko pod
  adresem lokalnym maszyny. Kryterium issue "dostępny z publicznego URL" oznacza tu endpoint
  webhooków.
- **FR-006**: Push do śledzonego brancha przykładowego repo MUST wyzwalać deploy w Coolify bez
  ręcznej akcji.
- **FR-007**: Webhook bez poprawnego podpisu/sekretu MUST NOT wyzwalać deployu; zachowanie to
  MUST zostać sprawdzone powtarzalnym testem.
- **FR-008**: Sekrety (tunel, Coolify, webhook) MUST NOT trafiać do repozytorium; brak
  wymaganego sekretu MUST przerywać uruchomienie czytelnym błędem.
- **FR-009**: Wyłączenie tunelu, Coolify lub maszyny `ops-stack` MUST NOT wpływać na już
  wdrożone apki działające na osobnych serwerach.
- **FR-010**: Weryfikacja MUST użyć jednego minimalnego wpisu testowego: aplikacji wdrożonej na VPS
  utworzonym przez provisioning z issue #1. Aplikacje MUST NOT być wdrażane na maszynie
  `ops-stack`.
- **FR-011**: Poza zakresem pozostają: Cloudflare Access na tunelu oraz podłączanie
  rzeczywistych apek jako serwerów zdalnych (issue #3).

### Key Entities

- **Orkiestrator wdrożeń**: lokalna instancja Coolify; jej trwałe dane i sekrety.
- **Publiczny endpoint**: adres HTTPS powiązany z tunelem; zakres udostępnionych ścieżek.
- **Webhook**: powiadomienie z GitHuba o pushu, uwierzytelnione sekretem wspólnym dla GitHuba
  i Coolify.
- **Wpis testowy**: przykładowe repo i cel wdrożenia służące wyłącznie weryfikacji.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Push do przykładowego repo rozpoczyna deploy w ciągu 60 sekund, bez ręcznej akcji.
- **SC-002**: 100% testowych żądań bez poprawnego podpisu nie wyzwala deployu.
- **SC-003**: Liczba portów otwartych w routerze i dostępnych z sieci domowej na potrzeby tej
  funkcji wynosi 0.
- **SC-004**: Aplikacja testowa odpowiada na 100% żądań podczas co najmniej 5 minut z
  wyłączonym tunelem i Coolify.
- **SC-005**: Operator, idąc wyłącznie za instrukcją z repo, uruchamia całość od zera w mniej
  niż 30 minut (bez czasu pobierania obrazów).

## Assumptions

- Na maszynie `ops-stack` trzeba najpierw zainstalować środowisko kontenerowe; wymaga to
  uprawnień administratora, więc robi to operator według instrukcji.
- Operator ma konto Cloudflare i konto GitHub z prawem dodania webhooka do przykładowego repo.
- Operator nie ma jeszcze domeny w Cloudflare. Do czasu jej dodania nie da się sprawdzić
  publicznego adresu ani webhooka end-to-end (User Story 2, SC-001); pozostaje to jawnie
  niewykonanym krokiem weryfikacji, a nie zaliczonym kryterium.
- Na tej samej maszynie działa już niezależny tunel do zdalnego dostępu (`pc`). Ta funkcja
  używa osobnego tunelu i nie zmienia istniejącego.
- Coolify nie musi działać stale; jego niedostępność blokuje tylko nowe deploye.
- Jest jeden operator; zarządzanie wieloma użytkownikami Coolify jest poza zakresem.
- Kopie zapasowe danych samego Coolify są poza zakresem tego issue.
