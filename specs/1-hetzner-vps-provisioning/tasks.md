---

description: "Task list template for feature implementation"
---

# Tasks: Provisioning VPS na Hetznerze z firewallem dla app-*

**Input**: Design documents from `/specs/1-hetzner-vps-provisioning/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/module-interface.md, quickstart.md

**Tests**: Nie zażądano osobnych testów automatycznych (infrastruktura jako kod). Weryfikacja
to `terraform fmt`/`validate`/`plan` (bezkosztowo) - ujęta jako zadania weryfikacyjne w
każdej fazie, zgodnie z `plan.md` sekcja Testing i Principle II konstytucji.

**Organization**: Zadania pogrupowane wg User Story ze `spec.md`, w kolejności priorytetów.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: może być wykonane równolegle (inny plik, brak zależności)
- **[Story]**: US1/US2/US3 wg `spec.md`
- Każdy opis zawiera dokładną ścieżkę pliku

## Path Conventions

Struktura z `plan.md` ("Project Structure"): `terraform/` w korzeniu repo, moduł w
`terraform/modules/app-vps/`.

---

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Szkielet katalogów Terraform i pliki wersji providera/Terraform, wspólne dla
wszystkich User Stories.

- [X] T001 [P] Utwórz `terraform/.gitignore` wykluczający `.terraform/`, `*.tfstate*` oraz
      `terraform.tfvars` (plan.md, Technical Context -> Storage; research.md sekcja 5)
- [X] T002 [P] Utwórz `terraform/versions.tf` (root) z `required_version >= 1.7` oraz
      `required_providers.hcloud` (`hetznercloud/hcloud`) (plan.md, Technical Context)
- [X] T003 [P] Utwórz `terraform/modules/app-vps/versions.tf` z tymi samymi
      `required_version`/`required_providers.hcloud` co T002 (plan.md, Technical Context)

**Checkpoint**: Szkielet katalogów i wersje providera gotowe - można zaczynać User Stories.

---

## Phase 2: User Story 1 - Postawienie VPS dla nowej apki jedną zmianą konfiguracji (Priority: P1) MVP (część 1/2)

**Goal**: Jedna definicja/zmienna (nazwa apki) + `terraform apply` tworzy dokładnie jeden
VPS na Hetznerze; zmiana/usunięcie apki = zmiana configu + `apply`/`destroy`.

**Independent Test**: `terraform plan -var-file=terraform.tfvars` z przykładowym configiem
pokazuje utworzenie dokładnie jednego `hcloud_server` na wpis w `var.apps`, bez błędów
(quickstart.md, "Bezkosztowa weryfikacja"; spec.md US1 Acceptance Scenario 1).

### Implementation for User Story 1

- [ ] T004 [P] [US1] Zdefiniuj zmienne modułu `app_name` (wymagana, string), `server_type`
      (default `"cx22"`), `location` (default `"fsn1"`) w
      `terraform/modules/app-vps/variables.tf` (data-model.md: VPS apki.app_name,
      VPS apki.server_type, VPS apki.location; research.md sekcja 4)
- [ ] T005 [US1] Zaimplementuj zasób `hcloud_server.this` w
      `terraform/modules/app-vps/main.tf`, z `name = var.app_name`, `server_type =
      var.server_type`, `location = var.location` (zależy od T004; data-model.md: VPS
      apki)
- [ ] T006 [US1] Zdefiniuj outputy `vps_ip` i `vps_id` w
      `terraform/modules/app-vps/outputs.tf` na podstawie zasobu `hcloud_server.this`
      utworzonego w T005 (zależy od T005; data-model.md: VPS apki.ip, VPS apki.id;
      contracts/module-interface.md, "Wyjścia (outputs.tf modułu)")
- [ ] T007 [P] [US1] Zdefiniuj w `terraform/variables.tf` (root) zmienną `hcloud_token`
      (sensitive, wymagana) oraz `apps` - mapę obiektów z polami `server_type`
      (opcjonalne), `location` (opcjonalne), `ssh_allowed_ips` (`list(string)`, wymagane),
      default `{}` (data-model.md: "Konfiguracja apek"; contracts/module-interface.md,
      "Wejścia root configu")
- [ ] T008 [US1] W `terraform/main.tf` skonfiguruj provider `hcloud` z `var.hcloud_token`
      oraz zainstancjonuj moduł `app` przez `for_each = var.apps`, przekazując
      `app_name = each.key`, `server_type`/`location` z `each.value` (zależy od T004, T007;
      research.md sekcja 6)
- [ ] T009 [US1] Zdefiniuj w `terraform/outputs.tf` (root) output `apps` - mapę
      `app_name -> { ip, id }` zbudowaną z outputów `module.app[*]` z T006 (zależy od T008;
      contracts/module-interface.md, "Wyjścia root configu"; FR-005)
- [ ] T010 [P] [US1] Utwórz `terraform/terraform.tfvars.example` z jednym przykładowym
      wpisem w `apps` (placeholder `ssh_allowed_ips`, bez realnego tokena), zgodnie z
      kontraktem z T007 (contracts/module-interface.md)
- [ ] T011 [US1] Zweryfikuj: z katalogu `terraform/` uruchom `terraform fmt -check
      -recursive`, `terraform init -backend=false`, `terraform validate`, `terraform plan
      -var-file=terraform.tfvars` - plan MUSI pokazać dokładnie jeden `hcloud_server` na
      wpis z T010, bez błędów (zależy od T001-T010; quickstart.md, "Bezkosztowa
      weryfikacja"; spec.md US1 Acceptance Scenario 1)

**Checkpoint**: Moduł tworzy VPS z jednej definicji/zmiennej; firewall jeszcze nie istnieje
(dochodzi w Phase 3) - ten checkpoint nie jest jeszcze bezpieczny do realnego `apply`.

---

## Phase 3: User Story 2 - Sieć apki domyślnie zamknięta poza niezbędnym ruchem (Priority: P1) MVP (część 2/2)

**Goal**: Każdy VPS od chwili utworzenia ma firewall blokujący wszystko poza SSH (z
dozwolonego zakresu) i portami 80/443 - bez okna czasowego bez ochrony.

**Independent Test**: `terraform plan` z pustym `ssh_allowed_ips` kończy się błędem
walidacji przed utworzeniem czegokolwiek; z niepustym - plan pokazuje `hcloud_firewall`
przypięty do serwera z regułami 22 (ograniczone)/80/443 (quickstart.md, "Bezkosztowa
weryfikacja"; spec.md US2 Acceptance Scenarios 1-3).

### Implementation for User Story 2

- [ ] T012 [US2] Dodaj zmienną `ssh_allowed_ips` (`list(string)`, bez defaultu) z blokiem
      `validation` odrzucającym pustą listę w `terraform/modules/app-vps/variables.tf`
      (data-model.md: Firewall apki.ssh_allowed_ips; FR-004; research.md sekcja 3)
- [ ] T013 [US2] Zaimplementuj zasób `hcloud_firewall` w
      `terraform/modules/app-vps/main.tf` z regułami inbound: TCP/22 ograniczone do
      `var.ssh_allowed_ips`, TCP/80 i TCP/443 z `0.0.0.0/0` i `::/0`; przypnij go do
      serwera z T005 przez `apply_to` w tym samym zasobie (zależy od T005, T012;
      research.md sekcja 2; data-model.md: Firewall apki; FR-003)
- [ ] T014 [US2] W `terraform/main.tf` przekaż `ssh_allowed_ips = each.value.ssh_allowed_ips`
      do wywołania modułu `app` (zależy od T008, T012)
- [ ] T015 [P] [US2] Uzupełnij wpis w `terraform/terraform.tfvars.example` o
      `ssh_allowed_ips` (przykładowy, nieprawdziwy zakres IP) (zależy od T010)
- [ ] T016 [US2] Zweryfikuj: (a) z `ssh_allowed_ips = []` w tymczasowej kopii tfvars
      `terraform plan` MUSI zakończyć się błędem walidacji przed utworzeniem zasobów
      (FR-004, Edge Case #1); (b) z poprawnym `terraform.tfvars.example` z T015
      `terraform plan` pokazuje `hcloud_firewall` przypięty do serwera z regułami
      22/80/443 (zależy od T011-T015; SC-002; spec.md US2 Acceptance Scenarios 1-3)

**Checkpoint**: User Stories 1 i 2 razem (oba P1) tworzą w pełni zabezpieczony VPS od
pierwszej sekundy istnienia - to jest realne MVP tej funkcji (patrz Core Constraint w
spec.md: VPS bez firewalla choćby przejściowo jest nieakceptowalny).

---

## Phase 4: User Story 3 - Zmiana lub usunięcie apki bez śladów w panelu Hetznera (Priority: P2)

**Goal**: Zmiana/usunięcie apki ogranicza się do edycji configu + `apply`/`destroy`, bez
ręcznych kroków w panelu Hetznera; dotyczy tylko zasobów tej jednej apki.

**Independent Test**: Z dwuelementowym `apps` w tfvars, usunięcie jednego wpisu i
`terraform plan` pokazuje `destroy` zaplanowany wyłącznie dla `hcloud_server`/
`hcloud_firewall` tej apki, bez wpływu na drugi wpis (quickstart.md, krok 7; spec.md US3
Acceptance Scenario 1).

### Implementation for User Story 3

- [ ] T017 [US3] Rozszerz `terraform/terraform.tfvars.example` o drugi wpis w `apps`
      (inna nazwa apki, własny `ssh_allowed_ips`), żeby przykład demonstrował wiele
      niezależnych apek jednocześnie (zależy od T015; contracts/module-interface.md,
      "Gwarancje kontraktu")
- [ ] T018 [US3] Zweryfikuj: z dwuelementowym configiem z T017 usuń jeden wpis z kopii
      tfvars i uruchom `terraform plan -var-file=<kopia>` - plan MUSI pokazać `destroy`
      wyłącznie dla zasobów usuniętej apki, drugi wpis bez zmian (zależy od T017; FR-006,
      FR-007; spec.md US3 Acceptance Scenario 1; quickstart.md, krok 7)

**Checkpoint**: Wszystkie trzy User Stories działają niezależnie i razem - gotowe do
manualnej weryfikacji end-to-end na realnym koncie Hetzner (quickstart.md).

---

## Phase 5: Polish & Cross-Cutting Concerns

**Purpose**: Spójność i higiena całego configu po zakończeniu wszystkich User Stories.

- [ ] T019 [P] Uruchom `terraform fmt -check -recursive` na całym `terraform/` i popraw
      ewentualne odstępstwa formatowania
- [ ] T020 Sprawdź, że `terraform.tfvars` (realny, z prawdziwym tokenem/IP) nie trafia do
      `git status`/staging, a `terraform.tfvars.example` nie zawiera żadnego realnego
      tokena ani adresu IP (contracts/module-interface.md, "Gwarancje kontraktu";
      research.md sekcja 5)

---

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: brak zależności - start od razu
- **User Story 1 (Phase 2)**: zależy od Setup
- **User Story 2 (Phase 3)**: zależy od Setup i od plików modułu/root utworzonych w
  User Story 1 (ten sam `main.tf`/`variables.tf`, więc sekwencyjnie po Phase 2, nie
  równolegle)
- **User Story 3 (Phase 4)**: zależy od Phase 2 i Phase 3 (korzysta z gotowego mechanizmu
  `for_each` i firewalla - żadnych nowych zasobów, tylko weryfikacja add/remove na
  istniejącej konstrukcji)
- **Polish (Phase 5)**: zależy od zakończenia Phase 2-4

### Parallel Opportunities

- T001-T003 (Setup) - różne pliki, równolegle
- T004, T007, T010 (US1) - różne pliki, równolegle; T005 (zależy od T004), T006 (zależy
  od T005), T008/T009 (zależą od poprzednich) sekwencyjnie
- T015 (US2) może iść równolegle z T012-T014 (inny plik)
- T019 (Polish) niezależne od T020

---

## Implementation Strategy

### MVP

User Story 1 i User Story 2 są obie priorytetu P1 i stanowią razem jedno minimalne,
bezpieczne wydanie: VPS bez firewalla choćby przejściowo jest wprost nieakceptowalny
(Core Constraint w spec.md), więc User Story 1 w izolacji (bez Phase 3) nie jest czymś, co
powinno trafić na realne konto Hetznera - jest za to w pełni weryfikowalna lokalnie
(`terraform plan`, Phase 2 checkpoint) jako krok pośredni.

1. Phase 1: Setup
2. Phase 2: User Story 1 - weryfikacja lokalna (`terraform plan`), bez realnego `apply`
3. Phase 3: User Story 2 - dopiero teraz całość jest bezpieczna do realnego `apply`/MVP
4. Phase 4: User Story 3 - potwierdza repeatability w kierunku zmiany/usunięcia
5. Phase 5: Polish

### Incremental Delivery

1. Setup -> szkielet gotowy
2. US1 -> moduł tworzy VPS (lokalnie zweryfikowane planem, nie wdrażane samodzielnie)
3. US1+US2 -> MVP: bezpieczny, w pełni funkcjonalny provisioning (można wdrożyć/zademonstrować)
4. +US3 -> potwierdzona repeatability zmiany/usunięcia
5. Polish -> higiena configu przed PR

---

## Notes

- [P] = różne pliki, brak zależności
- Etykieta [Story] mapuje zadanie na User Story ze spec.md
- Brak osobnych testów jednostkowych - weryfikacja to `terraform validate`/`plan` (zadania
  T011, T016, T018) plus manualny scenariusz end-to-end w `quickstart.md`, odrębny od tej
  sesji implementacyjnej (wymaga realnego tokena/kosztu po stronie operatora)
- Commit po każdym zadaniu lub spójnej grupie zadań, zgodnie z `/ai-sdlc:work`
