# Implementation Plan: Ansible - wspólny zestaw agentów na VPS apki

**Branch**: `issue-3` | **Date**: 2026-08-03 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/3-ansible-agent-baseline/spec.md`

## Summary

Nowy katalog `ansible/` z jednym playbookiem. Polecenie z nazwą apki instaluje na jej VPS Dockera
i Grafana Alloy, a potem dodaje serwer do lokalnego Coolify przez jego API. Alloy wysyła logi i
metryki prosto do Grafana Cloud z etykietą `app`. Jeden dashboard z repo pokazuje wszystkie apki.
Terraform zaczyna wgrywać na nowe serwery także klucz SSH operatora. PR zamyka #3 i #5; backup
jest w całości w #4.

```bash
cd ansible
uv run ansible-playbook baseline.yml -J -l demo   # jedna apka
uv run ansible-playbook baseline.yml -J           # wszystkie
```

## Technical Context

**Language/Version**: Ansible (`ansible-core` 2.22.1, przez `uv`, z plikiem blokady), konfiguracja
Alloy, HCL (Terraform)

**Primary Dependencies**: na VPS: Docker CE `29.10.2` z repo Dockera, Alloy `1.22.1` z repo Grafany;
lokalnie: Coolify `4.7.10` (API). Tylko moduły wbudowane w Ansible, bez dodatkowych kolekcji

**Storage**: na VPS: dziennik systemd z limitem 1 GB; lokalnie: `ansible/secrets.yml` zaszyfrowany
Ansible Vault i poza Gitem

**Testing**: `ansible-lint`, `--syntax-check`, `alloy validate`, test inwentarza offline, scenariusze
na żywym VPS w `quickstart.md`

**Target Platform**: Ubuntu 24.04 (VPS), Fedora 44 (maszyna `ops-stack`)

**Project Type**: konfiguracja infrastruktury

**Performance Goals**: pełny baseline poniżej 15 min; telemetria widoczna do 2 min

**Constraints**: zero nowych portów publicznych; poniżej 1000 serii na VPS; działające apki bez
przerwy przy powtórnym przebiegu; nic na VPS nie zależy od `ops-stack`

**Scale/Scope**: jeden operator, kilka do kilkunastu apek

## Najważniejsze decyzje

Uzasadnienia i odrzucone warianty są w [research.md](./research.md).

1. **Nazwa apki to nazwa hosta w Ansible.** Lista apek i adresy IP pochodzą z `terraform output`,
   więc niczego nie wpisuje się drugi raz.
2. **Coolify nie ma agenta na VPS.** Łączy się przez SSH, więc "agent Coolify" to Docker, jego klucz
   i wpis serwera. Wpis tworzy Ansible przez API na `127.0.0.1:8000`. Istniejący wpis o tej
   nazwie dostaje nowy adres i klucz hosta, nie duplikat.
3. **Logi kontenerów idą przez journald.** Alloy czyta tylko dziennik systemowy, więc działa bez
   roota i bez dostępu do gniazda Dockera, które w praktyce daje roota.
4. **Tylko metryki serwera, bez osobnych metryk kontenerów.** Te wymagałyby roota dla Alloy, a na
   VPS działa jedna apka.
5. **Sekrety w zaszyfrowanym pliku.** Token Coolify pozwala wdrażać na każdy VPS, dlatego nie może
   leżeć jawnie na koncie operatora. Ansible pyta o hasło przy każdym uruchomieniu.
6. **Osobny klucz SSH operatora, z hasłem.** Ansible loguje się jako `root`, tak jak Coolify.
7. **Dashboard importuje się ręcznie, raz.** Automatyzacja jednego pliku wymagałaby kolejnego
   tokena z prawem zmiany Grafany.

## Przebieg playbooka

1. **Sprawdzenie wstępne** (nic nie zmienia): komplet sekretów, odpowiada API Coolify, istnieje
   klucz `coolify-app-servers`, VPS to Ubuntu 24.04.
2. **`docker`**: wyłączone logowanie hasłem, limit dziennika, Docker z `live-restore` i journald.
3. **`alloy`**: pakiet, konfiguracja, token; na końcu dowód, że dane zostały przyjęte.
4. **`coolify_server`**: utworzenie lub poprawa wpisu, walidacja i start proxy, oczekiwanie na stan
   "osiągalny i używalny". Gdy wszystko się zgadza, nie wysyła żadnej zmiany.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Prostota**: PASS. Jeden playbook, trzy krótkie role, bez kolekcji i bez Molecule.
- **II. Zmiany weryfikowalne**: PASS. Każde wymaganie ma test offline albo krok w `quickstart.md`.
- **III. Jawność decyzji**: PASS. Decyzje w `research.md`, pułapki w `ansible/NOTES.md`.

Wynik po fazie projektowej: bez zmian, brak naruszeń.

## Project Structure

### Documentation (this feature)

```text
specs/3-ansible-agent-baseline/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/telemetry-labels.md
└── tasks.md                     # powstaje po akceptacji planu
```

### Source Code (repository root)

```text
ansible/
├── pyproject.toml, uv.lock      # przypięte ansible-core i ansible-lint
├── ansible.cfg
├── inventory.sh                 # apki i adresy z terraform output
├── baseline.yml                 # jedyny playbook
├── group_vars/all.yml           # wersje i ustawienia jawne
├── secrets.example.yml          # nazwy sekretów bez wartości
├── roles/docker/
├── roles/alloy/
├── roles/coolify_server/
├── tests/offline.sh             # lint, składnia, inwentarz, sekrety poza Gitem
├── .gitignore                   # secrets.yml
└── NOTES.md
grafana/
└── app-dashboard.json           # jeden dashboard, zmienna $app
terraform/                       # nowa zmienna operator_ssh_public_key
NOTES.md                        # status, nowy podział #3/#4/#5
```

**Structure Decision**: `ansible/` obok `terraform/` i `coolify/`. Dashboard jest osobno, bo nie
należy do żadnego serwera.

## Co robi operator

Kod powstaje i jest sprawdzany offline. Te kroki wymagają Twoich kont, haseł lub zgody na usunięcie
serwera:

1. Utworzyć klucz SSH i wpisać jego część publiczną do `terraform.tfvars`.
2. W Coolify włączyć API i utworzyć token z prawami `read`, `write`, `deploy`.
3. W Grafana Cloud utworzyć token z prawami `metrics:write` i `logs:write`.
4. Zapisać oba tokeny w `secrets.yml` i zaszyfrować plik.
5. Odtworzyć `demo` przez Terraform, poprawić rekord DNS, uruchomić playbook, wdrożyć `app-demo`.
6. Zaimportować dashboard.

## Kolejność i zakres weryfikacji

| Etap | Co sprawdza | Czego wymaga |
|---|---|---|
| 1. Offline | lint, składnia, inwentarz, plan Terraform, sekrety poza Gitem | niczego |
| 2. Świeży VPS | jedno polecenie, wpis w Coolify, porty, czas | kroków 1-5 operatora |
| 3. Grafana | logi i metryki z `app`, liczba serii, dashboard | kroku 6 |
| 4. Trwałość | drugi przebieg bez zmian przy działającej apce, restart VPS | etapu 2 |

PR powstaje po etapie 1. `Closes #3` i `Closes #5` trafią do niego dopiero po etapach 2-4; do tego
czasu ma `Refs`.

## Ryzyka

- **Odtworzenie `demo` usuwa z serwera wszystko**, także wolumeny aplikacji testowej. Przed tym
  krokiem trzeba potwierdzić, że nie ma tam nic do zachowania.
- **Token Grafany jest wspólny dla wszystkich VPS-ów.** Po włamaniu na jeden można wysyłać fałszywe
  dane pod nazwą innej apki, a także fałszywe zdarzenia bezpieczeństwa PC, i wyczerpać wspólny
  limit. Nie da się niczego odczytać. Token jest inny niż na PC, więc można go unieważnić osobno.
- **Logi apek trafiają do Grafana Cloud w całości.** Apka nie może wypisywać sekretów ani danych
  osobowych.
- **Pierwsze połączenie SSH ufa kluczowi serwera bez sprawdzenia.** Każda późniejsza zmiana klucza
  zatrzymuje playbook. Ten sam klucz dostaje Coolify.
- **Aktualizacje Dockera i Alloy nie są automatyczne.** Nowa wersja wymaga zmiany w repo i
  uruchomienia playbooka.
- **Darmowy limit Grafany jest wspólny** z monitoringiem PC i wszystkimi apkami.

## Complexity Tracking

Brak naruszeń do uzasadnienia.
