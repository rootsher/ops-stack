# Feature Specification: Provisioning VPS na Hetznerze z firewallem dla app-*

> **Aktualizacja (issue #2)**: porty 80/443 są zawężone do zakresów Cloudflare, a serwer dostaje
> klucz SSH Coolify. Stan bieżący: `terraform/NOTES.md`.

**Feature Branch**: `issue-1`

**Created**: 2026-08-03

**Status**: Draft

**Input**: Issue #1 - "Terraform: provisioning VPS na Hetznerze z firewallem dla app-*". Brak zautomatyzowanego sposobu stawiania VPS dla nowej apki. Każda apka ma mieć dedykowany VPS na Hetznerze (one app per VPS) z zamkniętym na poziomie sieci firewallem, zarządzanym jako kod.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Postawienie VPS dla nowej apki jedną zmianą konfiguracji (Priority: P1)

Jako operator `ops-stack` chcę postawić nowy, dedykowany VPS dla nowej apki poprzez jedną
definicję/zmienną (nazwa apki) i jedno polecenie, zamiast ręcznej konfiguracji w panelu
Hetznera.

**Why this priority**: To jest cały sens issue - bez tego każda nowa apka wymaga ręcznego,
niepowtarzalnego klikania w konsoli Hetznera, co jest dokładnie tym, czego architektura
`ops-stack` ma unikać.

**Independent Test**: Można przetestować samodzielnie, podając nazwę nowej apki jako zmienną
i uruchamiając polecenie provisioningu - w wyniku powstaje jeden nowy, działający VPS bez
żadnego ręcznego kroku w panelu Hetznera.

**Acceptance Scenarios**:

1. **Given** brak VPS dla apki "demo", **When** operator uruchamia provisioning z nazwą apki
   "demo", **Then** powstaje dokładnie jeden nowy VPS dedykowany tej apce.
2. **Given** VPS dla apki już istnieje, **When** operator zmienia konfigurację tej apki (np.
   typ VPS) i ponownie uruchamia provisioning, **Then** zmiana jest odzwierciedlona na
   istniejącym zasobie bez ręcznej interwencji.

---

### User Story 2 - Sieć apki domyślnie zamknięta poza niezbędnym ruchem (Priority: P1)

Jako operator chcę, żeby każdy nowo postawiony VPS miał od razu firewall ograniczający ruch
przychodzący z internetu do SSH (tylko z zaufanego źródła) oraz portów 80/443, tak żeby nowa
apka nigdy nie była przez chwilę wystawiona bez ochrony.

**Why this priority**: Bezpieczeństwo sieciowe ma obowiązywać od pierwszej sekundy istnienia
VPS, nie jako krok "do zrobienia później" - stawianie VPS bez firewalla choćby na chwilę jest
nieakceptowalne.

**Independent Test**: Można przetestować samodzielnie, stawiając VPS i próbując połączyć się
z nim z nieautoryzowanego adresu IP na porcie innym niż 80/443/SSH - połączenie musi zostać
odrzucone; SSH z dozwolonego adresu oraz 80/443 z dowolnego adresu muszą działać.

**Acceptance Scenarios**:

1. **Given** nowo postawiony VPS, **When** ktokolwiek próbuje połączyć się na port inny niż
   SSH/80/443, **Then** połączenie jest blokowane.
2. **Given** nowo postawiony VPS, **When** operator łączy się po SSH z dozwolonego adresu
   IP/zakresu, **Then** połączenie się udaje.
3. **Given** nowo postawiony VPS, **When** ktokolwiek łączy się po SSH z adresu spoza
   dozwolonego zakresu, **Then** połączenie jest blokowane.

---

### User Story 3 - Zmiana lub usunięcie apki bez śladów w panelu Hetznera (Priority: P2)

Jako operator chcę, żeby zmiana lub usunięcie apki ograniczały się do zmiany configu i
uruchomienia provisioningu/deprowizjonowania, bez konieczności sprzątania czegokolwiek ręcznie
w panelu Hetznera.

**Why this priority**: Utrzymuje repeatability z User Story 1 również w kierunku odwrotnym  - 
bez tego stan w Hetznerze z czasem rozjeżdża się z konfiguracją w repo.

**Independent Test**: Można przetestować samodzielnie, usuwając wpis konfiguracyjny apki i
uruchamiając deprowizjonowanie - VPS i jego firewall znikają, bez pozostałości widocznych w
panelu Hetznera.

**Acceptance Scenarios**:

1. **Given** apka skonfigurowana i jej VPS istnieje, **When** operator usuwa jej konfigurację i
   uruchamia deprowizjonowanie, **Then** VPS i powiązany firewall przestają istnieć.

---

### Edge Cases

- Co się dzieje, gdy operator nie poda dozwolonego adresu/zakresu IP dla SSH? System nie
  powinien utworzyć firewalla, który pozostawia SSH otwarte dla całego internetu.
- Co się dzieje, gdy nazwa apki jest niepoprawna (puste, duplikat już istniejącej apki)?
  Provisioning musi to sygnalizować błędem przed utworzeniem jakiegokolwiek zasobu, a nie
  tworzyć zduplikowany/niejednoznaczny VPS.
- Co się dzieje przy ponownym uruchomieniu provisioningu bez żadnej zmiany konfiguracji?
  Nie powinno powstać nic nowego ani nie powinna nastąpić żadna destrukcyjna zmiana na
  istniejącym VPS.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST umożliwiać utworzenie dokładnie jednego VPS na Hetznerze dla jednej
  apki na podstawie pojedynczej definicji/zmiennej (nazwa apki), bez ręcznych kroków w panelu
  Hetznera.
- **FR-002**: System MUST pozwalać skonfigurować typ/rozmiar VPS per apka, z sensownym
  wariantem domyślnym, gdy operator go nie poda.
- **FR-003**: System MUST tworzyć dla każdego VPS firewall, który domyślnie blokuje cały ruch
  przychodzący z internetu poza: SSH z jawnie dozwolonego adresu/zakresu IP oraz portami
  80/443 z dowolnego źródła.
- **FR-004**: System MUST odmówić utworzenia firewalla dopuszczającego SSH bez ograniczenia do
  konkretnego adresu/zakresu IP (brak jawnie podanego zakresu = błąd konfiguracji, nie "SSH
  otwarte dla wszystkich").
- **FR-005**: System MUST udostępniać jako wynik provisioningu adres IP oraz identyfikator
  utworzonego VPS, w formie gotowej do wykorzystania przez kolejny etap (konfigurację
  Ansible).
- **FR-006**: System MUST pozwalać na zmianę konfiguracji istniejącej apki (np. typ VPS)
  poprzez zmianę configu i ponowne uruchomienie provisioningu, bez ręcznej interwencji w
  panelu Hetznera.
- **FR-007**: System MUST pozwalać na usunięcie VPS i jego firewalla dla danej apki poprzez
  usunięcie jej konfiguracji i uruchomienie deprowizjonowania, bez ręcznej interwencji w
  panelu Hetznera.
- **FR-008**: System MUST pozostawić konfigurację oprogramowania wewnątrz VPS (co jest
  zainstalowane, jak jest uruchomione) poza zakresem tej funkcji - to należy do oddzielnego
  etapu (Ansible).
- **FR-009**: System MUST pozostawić poza zakresem tej funkcji: ograniczenie portów 80/443 do
  zakresów IP Cloudflare oraz prywatną sieć między VPS-ami różnych apek.

### Key Entities

- **VPS apki**: pojedynczy serwer na Hetznerze dedykowany jednej apce (one app per VPS);
  kluczowe atrybuty: nazwa apki, typ/rozmiar, adres IP, identyfikator.
- **Firewall apki**: zestaw reguł sieciowych powiązany 1:1 z VPS apki; kluczowe atrybuty:
  dozwolony zakres IP dla SSH, otwarte porty 80/443, domyślna polityka blokowania reszty
  ruchu.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Postawienie nowego, w pełni działającego VPS dla apki wymaga jednej zmiany
  konfiguracji i jednego uruchomienia provisioningu - zero ręcznych kroków w panelu Hetznera.
- **SC-002**: 100% ruchu przychodzącego do nowo postawionego VPS poza SSH (z dozwolonego
  zakresu) i portami 80/443 jest blokowane od momentu utworzenia VPS, bez okna czasowego bez
  ochrony.
- **SC-003**: Usunięcie lub zmiana konfiguracji apki wymaga wyłącznie zmiany configu i
  ponownego uruchomienia provisioningu/deprowizjonowania - zero ręcznych kroków w panelu
  Hetznera.
- **SC-004**: Dane wyjściowe provisioningu (adres IP, identyfikator VPS) są dostępne od razu
  po jego zakończeniu, bez konieczności ręcznego wyszukiwania ich w panelu Hetznera.

## Assumptions

- Region Hetznera dla tworzonych VPS ma sensowną wartość domyślną (np. najbliższy region UE)
  i może zostać ujawniony jako zmienna w przyszłości, jeśli pojawi się taka potrzeba - issue
  tego nie wymaga wprost.
- Dozwolony zakres IP dla SSH jest przekazywany jako parametr wejściowy przy provisioningu, a
  nie zaszyty na stałe w kodzie.
- Jedno wywołanie provisioningu odpowiada jednej apce/jednemu VPS; wiele apek oznacza wiele
  niezależnych wywołań/instancji tej samej definicji, zgodnie z zasadą "one app per VPS" z
  architektury `ops-stack`.
- Stan provisioningu (lista utworzonych zasobów i ich konfiguracja) jest na tym etapie
  trzymany lokalnie na maszynie, na której działa `ops-stack`, zgodnie z tym, że `ops-stack`
  działa lokalnie - scentralizowane/zdalne przechowywanie tego stanu nie jest wymagane przez
  to issue i pozostaje poza zakresem.
- Konfiguracja oprogramowania wewnątrz VPS (Docker, agent Coolify, Alloy, backup agent) nie
  jest częścią tej funkcji - zgodnie z issue, to zakres oddzielnego etapu (Ansible, issue #3).
