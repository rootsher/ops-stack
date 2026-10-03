# Feature Specification: Ansible - wspólny zestaw agentów na VPS apki

**Feature Branch**: `issue-3`

**Created**: 2026-08-03

**Status**: Draft

**Input**: Issue #3 - "Ansible: wspólny template agentów na VPS apki". Każda apka ma mieć VPS z tym samym zestawem agentów (Coolify remote agent, Grafana Alloy, agent backupowy) niezależnie od stacku apki, żeby baseline telemetrii, deploymentu i backupu był spójny i nie wymagał ręcznej konfiguracji dla każdej nowej apki.

## Clarifications

### Session 2026-08-03

- Q: Co znaczy "agent backupowy wystartowany" bez docelowej konfiguracji? -> A: Backup robimy na końcu: cały agent backupowy przechodzi do issue #4. Program archiwizujący musi być dostępny przy bazie, w jej kontenerze, więc sama instalacja na VPS nic by nie dała.
- Q: Ile z Grafany robimy w #3? -> A: Całość razem z #5: wysyłka logów i metryk z etykietą `app` oraz jeden dashboard z wyborem apki. PR zamyka #3 i #5.
- Q: Jak przygotować serwer do testu "świeży VPS"? -> A: Odtworzyć `demo` przez Terraform z kluczem Coolify i kluczem operatora.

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

### User Story 2 - Logi i metryki każdej apki w Grafanie (Priority: P1)

Jako operator chcę, żeby to samo polecenie uruchomiło agenta telemetrii, a logi i metryki VPS-a i
apki trafiały do Grafana Cloud, gdzie na jednym dashboardzie wybieram apkę z listy.

**Why this priority**: To druga połowa wspólnego baseline'u; bez niej nie widać, co dzieje się na
serwerach.

**Independent Test**: Po wykonaniu polecenia otworzyć dashboard, wybrać apkę i zobaczyć jej świeże
logi i metryki; powtórzyć po restarcie VPS i przy wyłączonym Coolify.

**Acceptance Scenarios**:

1. **Given** VPS po wykonaniu polecenia, **When** operator wybiera apkę na dashboardzie, **Then**
   widzi jej logi i metryki serwera, oznaczone nazwą apki.
2. **Given** VPS po wykonaniu polecenia, **When** serwer zostaje zrestartowany, **Then** agent
   wstaje sam i wznawia wysyłkę bez udziału `ops-stack`.
3. **Given** działający dashboard, **When** baseline dostaje kolejna apka, **Then** pojawia się ona
   na liście wyboru bez żadnej zmiany w Grafanie.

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
- Brak danych dostępowych do Grafana Cloud: czytelny błąd, zanim cokolwiek się zmieni na serwerze.
- Grafana Cloud chwilowo niedostępna: apka działa dalej, a agent sam wznawia wysyłkę.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST doprowadzać VPS do pełnego baseline'u jednym poleceniem, którego jedynym
  wymaganym parametrem jest nazwa apki; adres serwera MUST pochodzić z wyniku provisioningu.
- **FR-002**: System MUST instalować i uruchamiać środowisko kontenerowe wymagane przez Coolify.
- **FR-003**: System MUST rejestrować VPS jako serwer zdalny w lokalnym Coolify bez ręcznych kroków
  w panelu i bez tworzenia duplikatów.
- **FR-004**: System MUST instalować i uruchamiać agenta telemetrii (Grafana Alloy), który wysyła
  do Grafana Cloud metryki serwera oraz logi systemu i kontenerów, każde z etykietą `app` równą
  nazwie apki. Osobne metryki kontenerów są poza zakresem: na VPS działa jedna apka.
- **FR-005**: Agent telemetrii i środowisko kontenerowe MUST uruchamiać się same po restarcie VPS i działać przy wyłączonym `ops-stack`.
- **FR-006**: Powtórne uruchomienie bez zmian w repo MUST NOT niczego zmieniać ani przerywać
  działania wdrożonych apek.
- **FR-007**: Zestaw agentów i ich wersje MUST być taki sam dla każdej apki, niezależnie od jej
  stacku; wersje MUST być przypięte w repozytorium.
- **FR-008**: W Grafana Cloud MUST istnieć jeden dashboard, trzymany w repozytorium, z wyborem apki;
  nowa apka MUST pojawiać się w nim bez zmian w Grafanie.
- **FR-009**: Sekrety (token Coolify, token Grafana Cloud, klucze SSH) MUST NOT trafiać do repozytorium ani do wyjścia
  polecenia.
- **FR-010**: Żaden agent MUST NOT otwierać portu dostępnego spoza VPS.
- **FR-011**: Operator MUST mieć do VPS dostęp własnym kluczem, odrębnym od klucza Coolify;
  logowanie hasłem MUST być wyłączone.
- **FR-012**: Token używany na VPS MUST pozwalać wyłącznie na wysyłanie telemetrii, nie na jej odczyt
  ani zmianę konfiguracji Grafany.
- **FR-013**: Zbierane dane MUST mieścić się w darmowym limicie Grafana Cloud (10 tys. aktywnych
  serii, 50 GB logów miesięcznie na wszystkie apki).
- **FR-014**: Poza zakresem: cały agent backupowy (#4), alerty per apka, tworzenie aplikacji w
  Coolify (#9), zmiany zapory.

### Key Entities

- **VPS apki**: serwer z provisioningu; nazwa apki, adres.
- **Baseline**: wspólny zestaw agentów z przypiętymi wersjami.
- **Wpis serwera w Coolify**: nazwa, adres, klucz dostępu, stan osiągalności.
- **Telemetria**: logi i metryki z etykietą `app`.
- **Dashboard**: jeden na wszystkie apki, z listą wyboru apki.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Świeży VPS osiąga pełny baseline i jest osiągalny w Coolify w mniej niż 15 minut, po
  jednym poleceniu i bez ręcznych kroków na serwerze.
- **SC-002**: Drugi przebieg bez zmian w repo zgłasza 0 zmian.
- **SC-003**: Działająca apka odpowiada na 100% żądań podczas powtórnego przebiegu.
- **SC-004**: Po restarcie VPS telemetria znów dociera w ciągu 2 minut, bez udziału `ops-stack`.
- **SC-005**: Liczba nowych portów dostępnych z internetu wynosi 0.
- **SC-006**: Nowe logi i metryki są widoczne na dashboardzie w ciągu 2 minut od powstania.
- **SC-007**: Jeden VPS wysyła mniej niż 1000 aktywnych serii metryk.

## Assumptions

- VPS pochodzi z provisioningu z issue #1 i ma znany, jeden system operacyjny (Ubuntu 24.04).
- Coolify zarządza serwerami zdalnymi przez SSH i nie instaluje osobnego programu-agenta; "agent
  Coolify" z issue oznacza tu dostęp jego kluczem, wymagane środowisko i wpis serwera w Coolify.
- Polecenie uruchamia operator z maszyny `ops-stack`; nie jest potrzebne do działania apek.
- Klucz publiczny Coolify trafia na serwer przy jego tworzeniu (issue #2).
- Token API lokalnego Coolify tworzy operator w panelu jednorazowo.
- Telemetria trafia do istniejącego stacku Grafana Cloud operatora, z osobnym tokenem dla VPS-ów;
  darmowy limit jest wspólny z monitoringiem PC.
- Odtworzenie `demo` usuwa wdrożoną aplikację testową i może zmienić adres IP; operator poprawia
  wtedy rekord DNS, a aplikację wdraża ponownie.
