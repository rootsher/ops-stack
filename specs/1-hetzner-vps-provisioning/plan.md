# Implementation Plan: Provisioning VPS na Hetznerze z firewallem dla app-*

**Branch**: `issue-1` | **Date**: 2026-08-03 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/1-hetzner-vps-provisioning/spec.md`

**Note**: This template is filled in by the `/speckit-plan` command; its definition describes the execution workflow.

## Summary

Reużywalny moduł Terraform (`terraform/modules/app-vps`) tworzący jeden VPS na Hetzner Cloud
wraz z dedykowanym Hetzner Cloud Firewall (SSH tylko z dozwolonego zakresu IP, 80/443 otwarte,
reszta domyślnie zablokowana) na podstawie jednej definicji/zmiennej - nazwy apki. Moduł jest
instancjonowany z poziomu jednego root configu (`terraform/`), gdzie każda apka to jeden wpis
w mapie zmiennych; dodanie/zmiana/usunięcie apki = edycja configu + `terraform apply`/
`destroy`, bez ręcznych kroków w panelu Hetznera. Output modułu (IP, ID VPS) jest
przeznaczony do konsumpcji przez przyszły etap Ansible (issue #3).

## Technical Context

**Language/Version**: Terraform (HCL2), `required_version >= 1.7`

**Primary Dependencies**: provider `hetznercloud/hcloud` (najnowsza wspierana wersja 1.x w
chwili implementacji)

**Storage**: Terraform state lokalnie na maszynie `ops-stack` (plik `terraform.tfstate` poza
Git, zgodnie z Assumptions w spec.md - `ops-stack` działa lokalnie, zdalny backend stanu nie
jest wymagany przez to issue)

**Testing**: `terraform fmt -check`, `terraform validate`, `terraform plan` z przykładowym
`terraform.tfvars` jako weryfikacja niewymagająca realnych zasobów/kosztów; faktyczny
`terraform apply`/`destroy` na prawdziwym koncie Hetzner to manualna weryfikacja operatora
udokumentowana w `quickstart.md` (wymaga jego własnego tokena API i świadomej decyzji o
poniesieniu kosztu VPS)

**Target Platform**: Hetzner Cloud (serwer docelowy: Linux VPS); uruchamiane z lokalnej
maszyny operatora (`ops-stack` jako control plane)

**Project Type**: Infrastructure-as-code (moduł Terraform), bez komponentu aplikacyjnego

**Performance Goals**: N/A - provisioning jednorazowy/rzadki, brak wymagań
wydajnościowych; nieistotne dla tej funkcji

**Constraints**: moduł nie może pozostawić SSH otwartego dla całego internetu nawet
przejściowo (FR-004); brak zależności od Cloudflare/origin-lock (poza zakresem, FR-009);
brak sieci prywatnej między VPS-ami (poza zakresem, FR-009)

**Scale/Scope**: rząd wielkości pojedynczych/kilkunastu apek (ekosystem osobisty); moduł
wywoływany wielokrotnie, raz na apkę

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Prostota ponad przedwczesną abstrakcję** - PASS. Jeden moduł (`app-vps`) z jasnym
  zestawem zmiennych, instancjonowany z mapy w root configu. Brak warstwy abstrakcji
  multi-cloud, brak generycznego "provisioning frameworka" - dokładnie to, czego wymaga
  issue, nic ponad to.
- **II. Zmiany weryfikowalne** - PASS. Weryfikacja przez `terraform fmt -check` +
  `terraform validate` + `terraform plan` (bezkosztowo, bez realnych zasobów) w ramach
  implementacji, plus manualny scenariusz w `quickstart.md` na realnym koncie Hetzner
  (tworzenie VPS, próby połączeń na dozwolone/zablokowane porty, `terraform destroy`) jako
  dowód spełnienia acceptance scenarios ze spec.md.
- **III. Jawność decyzji technicznych** - PASS. Nietrywialne decyzje (lokalny state, brak
  origin-lock na tym etapie, domyślny region/typ VPS) są zapisane w `research.md` i
  Assumptions w `spec.md`; trafią też do opisu PR.

Brak naruszeń - sekcja Complexity Tracking pozostaje pusta.

## Project Structure

### Documentation (this feature)

```text
specs/1-hetzner-vps-provisioning/
├── plan.md              # This file (/speckit-plan command output)
├── research.md          # Phase 0 output (/speckit-plan command)
├── data-model.md        # Phase 1 output (/speckit-plan command)
├── quickstart.md        # Phase 1 output (/speckit-plan command)
├── contracts/           # Phase 1 output (/speckit-plan command)
└── tasks.md             # Phase 2 output (/speckit-tasks command - NOT created by /speckit-plan)
```

### Source Code (repository root)

```text
terraform/
├── modules/
│   └── app-vps/
│       ├── main.tf           # hcloud_server + hcloud_firewall
│       ├── variables.tf      # app_name, server_type, location, ssh_allowed_ips
│       ├── outputs.tf        # vps_ip, vps_id
│       └── versions.tf       # required_providers / required_version
├── main.tf                   # root: module "app" na apkę, iterowane po mapie var.apps
├── variables.tf               # root: apps (map), hcloud_token (sensitive)
├── outputs.tf                 # root: mapa app_name -> {ip, id}
├── versions.tf                # root: required_providers / required_version
├── terraform.tfvars.example   # przykładowa konfiguracja (bez realnego tokena/IP)
└── .gitignore                 # .terraform/, *.tfstate*, terraform.tfvars
```

**Structure Decision**: Jeden katalog `terraform/` w korzeniu repo (pierwszy kod
infrastruktury w `ops-stack` - repo było dotąd puste poza szkieletem spec-kit). Reużywalny
moduł `modules/app-vps/` enkapsuluje VPS+firewall dla jednej apki; root config instancjonuje
go raz na wpis w mapie `var.apps`, więc dodanie/zmiana/usunięcie apki to edycja jednego
configu, zgodnie z FR-001/FR-006/FR-007. Brak osobnego katalogu `tests/` - weryfikacja tej
funkcji to `terraform validate`/`plan` plus manualny scenariusz w `quickstart.md`, nie
testy jednostkowe w sensie kodu aplikacyjnego.

## Complexity Tracking

> **Fill ONLY if Constitution Check has violations that must be justified**

| Violation | Why Needed | Simpler Alternative Rejected Because |
|-----------|------------|-------------------------------------|
| [e.g., 4th project] | [current need] | [why 3 projects insufficient] |
| [e.g., Repository pattern] | [specific problem] | [why direct DB access insufficient] |
