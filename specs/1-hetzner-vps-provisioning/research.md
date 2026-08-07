# Research: Provisioning VPS na Hetznerze z firewallem dla app-*

> **Aktualizacja (issue #2)**: porty 80/443 są zawężone do zakresów Cloudflare, a serwer dostaje
> klucz SSH Coolify. Stan bieżący: `terraform/NOTES.md`.

## 1. Provider Terraform dla Hetzner Cloud

**Decision**: `hetznercloud/hcloud` (oficjalny provider Hetznera w Terraform Registry).

**Rationale**: Jedyny oficjalnie wspierany provider dla Hetzner Cloud API; pokrywa zarówno
`hcloud_server`, jak i `hcloud_firewall` - dokładnie zasoby wymagane przez FR-001..FR-003.
Zgodny z decyzją technologiczną już zapisaną w `NOTES.md` ("IaC: Terraform").

**Alternatives considered**:
- Skrypty wokół `hcloud` CLI / Hetzner API bezpośrednio - odrzucone: to nie jest IaC z
  deklaratywnym stanem i `plan`/`apply`/`destroy`, czyli nie spełnia FR-006/FR-007
  ("zmiana configu + apply/destroy, bez ręcznych kroków").
- Packer/inne narzędzia do obrazów - poza zakresem (to issue dotyczy samego VPS+sieci, nie
  obrazu systemu).

## 2. Model firewalla: domyślne blokowanie poza SSH/80/443

**Decision**: Jeden `hcloud_firewall` per apka, z jawną listą reguł `rule` (inbound) dla:
TCP/22 ograniczone do `var.ssh_allowed_ips`, TCP/80 i TCP/443 z `0.0.0.0/0` + `::/0`. Firewall
przypięty do VPS przez `firewall_ids` na zasobie `hcloud_server`, nie przez blok `apply_to` na
zasobie `hcloud_firewall`.

**Rationale**: Hetzner Cloud Firewall działa na zasadzie "default deny" dla ruchu
przychodzącego - każdy port bez jawnej reguły `rule` jest blokowany. Wystarczy zdefiniować
wyłącznie reguły *allow* dla portów, które mają być otwarte; nie trzeba (i nie da się w ten
sposób) dodawać jawnej reguły "deny all". Kierunek przypięcia ma jednak znaczenie dla SC-002:
`apply_to` na `hcloud_firewall` odwołujący się do `hcloud_server.this.id` sprawia, że
Terraform tworzy najpierw serwer (realne wywołanie API "create server" - VPS dostaje
publiczny adres IP bez żadnego firewalla), dopiero potem firewall, i dopiero potem osobne
wywołanie "przypnij firewall do serwera" - to realne okno czasowe bez ochrony, mimo że oba
zasoby powstają w tym samym `terraform apply` (code review z sesji implementacyjnej to
wykrył i potwierdził przez `terraform graph`). `firewall_ids` na `hcloud_server` odwraca tę
zależność: firewall powstaje first, a serwer jest tworzony z już ustawionym `firewall_ids` w
tym samym wywołaniu API "create server" - bez okna bez ochrony, zgodnie z SC-002 i
Acceptance Scenarios z User Story 2.

**Alternatives considered**:
- `apply_to` na `hcloud_firewall` zamiast `firewall_ids` na `hcloud_server` - odrzucone: mimo
  pozornej prostoty 1:1, tworzy kolejność create-server-przed-firewallem, czyli realne okno
  bez ochrony (patrz Rationale powyżej); to nie jest teoretyczny niuans, tylko zweryfikowany
  przez `terraform graph` fakt o kolejności wywołań API.
- `hcloud_firewall_attachment` jako osobny zasób - odrzucone na rzecz prostszego,
  jednoznacznego przypięcia 1:1 przez `firewall_ids` (Principle I - prostota); rozważyć
  ponownie tylko, gdyby pojawiła się potrzeba współdzielenia jednego firewalla przez wiele
  serwerów (brak takiej potrzeby w tym issue - one app per VPS).
- Reguły na poziomie `iptables`/`ufw` wewnątrz VPS zamiast Cloud Firewall - odrzucone: to
  warstwa sieciowa poza samym VPS (Hetzner Cloud Firewall), zgodna z architekturą
  "network perimeter" z `NOTES.md"; konfiguracja wewnątrz VPS to osobny etap (Ansible).

## 3. Brak jawnego zakresu IP dla SSH (FR-004)

**Decision**: `ssh_allowed_ips` jako wymagana zmienna (`variable` bez `default`), typu
`list(string)`, z `validation` blokiem wymuszającym niepustą listę.

**Rationale**: Terraform odrzuci `plan`/`apply` komunikatem walidacyjnym, zanim jakikolwiek
zasób powstanie, jeśli zmienna nie zostanie podana lub będzie pusta - realizuje to wprost
Edge Case "co się dzieje, gdy operator nie poda dozwolonego zakresu IP" bez pisania
dodatkowej logiki.

**Alternatives considered**: Zmienna z domyślną wartością `0.0.0.0/0` i osobny warunek
blokujący - odrzucone: zostawia furtkę na "cichy" niebezpieczny default; brak defaultu jest
prostszy i bezpieczniejszy (Principle I + FR-004 wprost).

## 4. Region i typ VPS - wartości domyślne

**Decision**: `server_type` domyślnie `"cx23"`, `location` domyślnie `"fsn1"` (Falkenstein,
DE - najbliższy region UE w ofercie Hetznera), oba konfigurowalne per apka przez zmienne
modułu.

**Rationale**: Spełnia FR-002 ("sensowny wariant domyślny, gdy operator go nie poda") bez
wymuszania decyzji przy każdym wywołaniu; zgodne z Assumptions w `spec.md`. Pierwotnie
zapisane tu (i w `NOTES.md`) jako `"cx22"`, zgodnie z ustaleniem z czatu z 2026-06-15  - 
przy pierwszym realnym `terraform apply` operatora okazało się, że API Hetznera nie zna
takiego typu (`cx22` nie istnieje), a realny odpowiednik tej klasy to `cx23`. Poprawione tu
i w module po potwierdzeniu listy typów bezpośrednio z `GET /v1/server_types`.

**Alternatives considered**: Brak defaultu, wymagane podanie za każdym razem - odrzucone,
niepotrzebne tarcie dla typowego przypadku (jedna osoba, jeden region).

## 5. Stan Terraform (state)

**Decision**: Lokalny backend (`local`, domyślny) - plik stanu na maszynie `ops-stack`, poza
Git (`.gitignore`).

**Rationale**: Zgodne z Assumptions w `spec.md` i architekturą `ops-stack` ("Runs locally");
zdalny backend (np. S3-compatible/Terraform Cloud) nie jest wymagany przez to issue i
wprowadzałby dodatkową złożoność/zależność bez bieżącej potrzeby (Principle I).

**Alternatives considered**: Zdalny backend na Backblaze B2 (skoro B2 jest już w ekosystemie
do backupów) - odłożone na przyszłość; dziś brak wielu równoległych operatorów/maszyn, więc
brak realnego powodu (no concrete current need = no abstraction, Principle I).

## 6. Granulacja modułu: jeden root config z mapą apek

**Decision**: Jeden reużywalny moduł `app-vps`, instancjonowany w root configu przez
`for_each` po mapie `var.apps` (klucz = nazwa apki, wartość = nadpisania typu/regionu).

**Rationale**: Realizuje FR-001/FR-006/FR-007 wprost: dodanie apki = nowy wpis w mapie,
usunięcie apki = usunięcie wpisu + `terraform apply` (Terraform sam wygeneruje plan
destroy dla tego jednego zasobu). Jeden stan dla wszystkich apek jest wystarczający przy
obecnej skali (Scale/Scope: pojedyncze/kilkanaście apek) i prostszy niż osobny stan per apka.

**Alternatives considered**: Osobny katalog/stan Terraform per apka (workspace per app)  - 
odrzucone na tym etapie jako przedwczesna złożoność; do rozważenia w przyszłości, gdyby liczba
apek lub potrzeba izolacji blast-radius między apkami istotnie wzrosły.
