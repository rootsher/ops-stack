# Feature Specification: Ansible - wspólny zestaw agentów na VPS apki

**Feature Branch**: `issue-3`

**Created**: 2026-08-03

**Status**: Draft

**Input**: Issue #3 - "Ansible: wspólny template agentów na VPS apki". Każda apka ma mieć VPS z tym samym zestawem agentów (Coolify remote agent, Grafana Alloy, agent backupowy) niezależnie od stacku apki, żeby baseline telemetrii, deploymentu i backupu był spójny i nie wymagał ręcznej konfiguracji dla każdej nowej apki.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Świeży VPS staje się gotowym celem wdrożeń (Priority: P1)

Jako operator chcę jednym poleceniem, podając tylko nazwę apki, przygotować świeży VPS i
podłączyć go do lokalnego Coolify, żeby móc od razu wdrażać na niego apkę.

**Why this priority**: Bez tego każda nowa apka wymaga ręcznych kroków na serwerze i w panelu.

**Independent Test**: Na świeżym VPS z Terraform uruchomić polecenie z nazwą apki, a potem
sprawdzić w Coolify, że serwer jest widoczny i osiągalny.

**Acceptance Scenarios**:

1. **Given** świeży VPS utworzony przez provisioning, **When** operator uruchamia polecenie z
   nazwą apki, **Then** VPS ma działające środowisko kontenerowe i jest w Coolify widoczny jako
   osiągalny serwer zdalny o nazwie tej apki.
2. **Given** serwer już podłączony do Coolify ręcznie, **When** operator uruchamia polecenie,
   **Then** nie powstaje drugi wpis tego samego serwera, a wdrożone na nim apki działają dalej.

---

### User Story 2 - Agenci telemetrii i backupu na każdym VPS (Priority: P1)

Jako operator chcę, żeby to samo polecenie zainstalowało i uruchomiło agenta telemetrii i agenta
backupowego, żeby issue #4 i #5 dokładały już tylko docelową konfigurację.

**Why this priority**: To druga połowa wspólnego baseline'u i warunek rozpoczęcia #4 i #5.

**Independent Test**: Po wykonaniu polecenia sprawdzić na VPS stan obu agentów, także po
restarcie serwera.

**Acceptance Scenarios**:

1. **Given** VPS po wykonaniu polecenia, **When** operator sprawdza stan agentów, **Then** oba są
   zainstalowane w przypiętej wersji i uruchomione.
2. **Given** VPS po wykonaniu polecenia, **When** serwer zostaje zrestartowany, **Then** agenci
   wstają sami, bez udziału `ops-stack`.

---

### User Story 3 - Bezpieczne powtórne uruchomienie (Priority: P1)

Jako operator chcę móc w dowolnej chwili uruchomić polecenie ponownie, dla jednej lub wszystkich
apek, żeby wyrównać konfigurację bez ryzyka dla działających apek.

**Why this priority**: Wspólna konfiguracja ma być aktualizowana z jednego miejsca na wszystkich
serwerach.

**Independent Test**: Uruchomić polecenie dwa razy z rzędu przy działającej apce; drugi przebieg
nie zgłasza zmian, a apka cały czas odpowiada.

**Acceptance Scenarios**:

1. **Given** VPS po udanym przebiegu, **When** operator uruchamia polecenie ponownie bez zmian w
   repo, **Then** raport pokazuje zero zmian.
2. **Given** działająca apka na VPS, **When** polecenie jest uruchamiane ponownie, **Then** apka
   odpowiada przez cały czas.

### Edge Cases

- Nieznana nazwa apki (brak jej w wyniku provisioningu): czytelny błąd, zanim cokolwiek się zmieni.
- Wyłączony lokalny Coolify lub brak dostępu do jego API: czytelny błąd; ponowne uruchomienie po
  naprawie dokańcza pracę.
- Przerwany przebieg: ponowne uruchomienie doprowadza serwer do pełnego stanu.
- VPS odtworzony pod tym samym adresem IP (nowy klucz hosta): instrukcja opisuje, jak świadomie
  zaufać nowemu kluczowi; weryfikacja klucza hosta nie jest wyłączana.
- Brak docelowej konfiguracji telemetrii i backupu (do czasu #4 i #5): agenci nie wysyłają
  danych i nie zapełniają logów błędami.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST doprowadzać VPS do pełnego baseline'u jednym poleceniem, którego jedynym
  wymaganym parametrem jest nazwa apki; adres serwera MUST pochodzić z wyniku provisioningu.
- **FR-002**: System MUST instalować i uruchamiać środowisko kontenerowe wymagane przez Coolify.
- **FR-003**: System MUST rejestrować VPS jako serwer zdalny w lokalnym Coolify bez ręcznych kroków
  w panelu i bez tworzenia duplikatów.
- **FR-004**: System MUST instalować i uruchamiać agenta telemetrii (Grafana Alloy) oraz agenta
  backupowego, bez docelowej konfiguracji wysyłki i backupu.
- **FR-005**: Agenci MUST uruchamiać się sami po restarcie VPS i działać przy wyłączonym `ops-stack`.
- **FR-006**: Powtórne uruchomienie bez zmian w repo MUST NOT niczego zmieniać ani przerywać
  działania wdrożonych apek.
- **FR-007**: Zestaw agentów i ich wersje MUST być takie same dla każdej apki, niezależnie od jej
  stacku; wersje MUST być przypięte w repozytorium.
- **FR-008**: Nazwa apki MUST być zapisana na VPS w miejscu, z którego #4 i #5 użyją jej jako
  etykiety telemetrii i nazwy zestawu backupów.
- **FR-009**: Sekrety (token Coolify, klucze SSH) MUST NOT trafiać do repozytorium ani do wyjścia
  polecenia.
- **FR-010**: Żaden agent MUST NOT otwierać portu dostępnego spoza VPS.
- **FR-011**: Operator MUST mieć do VPS dostęp własnym kluczem, odrębnym od klucza Coolify;
  logowanie hasłem MUST być wyłączone.
- **FR-012**: Poza zakresem: etykiety i dashboardy (#5), konfiguracja PITR/LTR (#4), tworzenie VPS
  i zapory (#1), tworzenie aplikacji w Coolify (#9).

### Key Entities

- **VPS apki**: serwer z provisioningu; nazwa apki, adres.
- **Baseline**: wspólny zestaw agentów z przypiętymi wersjami.
- **Wpis serwera w Coolify**: nazwa, adres, klucz dostępu, stan osiągalności.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Świeży VPS osiąga pełny baseline i jest osiągalny w Coolify w mniej niż 15 minut, po
  jednym poleceniu i bez ręcznych kroków na serwerze.
- **SC-002**: Drugi przebieg bez zmian w repo zgłasza 0 zmian.
- **SC-003**: Działająca apka odpowiada na 100% żądań podczas powtórnego przebiegu.
- **SC-004**: Po restarcie VPS 100% agentów działa w ciągu 2 minut, bez udziału `ops-stack`.
- **SC-005**: Liczba nowych portów dostępnych z internetu wynosi 0.

## Assumptions

- VPS pochodzi z provisioningu z issue #1 i ma znany, jeden system operacyjny (Ubuntu 24.04).
- Coolify zarządza serwerami zdalnymi przez SSH i nie instaluje osobnego programu-agenta; "agent
  Coolify" z issue oznacza tu dostęp jego kluczem, wymagane środowisko i wpis serwera w Coolify.
- Polecenie uruchamia operator z maszyny `ops-stack`; nie jest potrzebne do działania apek.
- Klucz publiczny Coolify trafia na serwer przy jego tworzeniu (issue #2).
- Token API lokalnego Coolify tworzy operator w panelu jednorazowo.
