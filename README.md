# ops-stack

Płaszczyzna sterowania dla małego ekosystemu aplikacji: tworzenie serwerów, wdrażanie, telemetria i kopie
baz. Działa lokalnie, na komputerze operatora. Każda apka ma własne repo i własny VPS, a produkcja **nie zależy**
od tego, czy `ops-stack` jest włączony.

| | |
|---|---|
| Serwery | Hetzner Cloud, jeden VPS na apkę (Terraform) |
| Konfiguracja VPS | Ansible: Docker, Grafana Alloy, backup bazy |
| Wdrażanie | Coolify (lokalnie) + Cloudflare Tunnel tylko dla webhooków GitHuba |
| CI | GitHub Actions, jeden wspólny workflow dla wszystkich `app-*` |
| Telemetria | Grafana Cloud (Loki + Prometheus), jeden dashboard z wyborem apki |
| Kopie | Backblaze B2: PITR 14 dni i zrzuty co tydzień przez 12 miesięcy (WAL-G), szyfrowane GPG |
| Ruch publiczny | Cloudflare (proxy, WAF, DDoS) przed każdą apką |

## Architektura

Trzy warstwy. Strzałki ciągłe działają stale. Przerywane tylko wtedy, gdy operator coś robi.

```mermaid
flowchart LR
  subgraph PC["ops-stack (PC operatora)"]
    TF[Terraform]
    AN[Ansible]
    CO[Coolify]
    CT[cloudflared]
  end

  subgraph APP["app-&lt;nazwa&gt; (VPS w Hetzner)"]
    direction TB
    APPC[kontener apki]
    DB[(PostgreSQL 18)]
    AL[Grafana Alloy]
    BK[app-backup + WAL-G]
    APPC --- DB
    DB --> BK
  end

  subgraph CLOUD["Chmura"]
    GH[GitHub]
    CF[Cloudflare]
    GC[Grafana Cloud]
    B2[(Backblaze B2)]
  end

  User((Użytkownik)) --> CF --> APPC
  AL --> GC
  BK --> B2
  GH -. webhook .-> CF -. tunel .-> CT --> CO
  CO -. SSH, deploy .-> APP
  TF -. API .-> APP
  TF -. stan .-> B2
  AN -. SSH .-> APP
  PC -. tylko odczyt .-> GC
```

**Zasada nadrzędna:** wyłączenie PC nie zatrzymuje apki, jej logów, metryk ani kopii. Bez `ops-stack` nie da się
tylko wdrożyć nowej wersji. Sprawdzone na żywo: [specs/4-postgres-backups/quickstart.md](specs/4-postgres-backups/quickstart.md), krok 8.

### Deploy

```mermaid
sequenceDiagram
  participant Dev as git push (main)
  participant GH as GitHub
  participant CI as GitHub Actions
  participant CF as Cloudflare Tunnel
  participant CO as Coolify (PC)
  participant VPS as VPS apki
  Dev->>GH: push
  GH->>CI: wspólny app-ci.yml (build, testy, obraz)
  GH->>CF: webhook (podpis HMAC)
  CF->>CO: tylko ścieżka webhooka, reszta 404
  CO->>VPS: SSH: build i start kontenera
  VPS-->>CO: /api/health, potem /api/ready
```

### Kopie bazy

```mermaid
flowchart LR
  PG[(Postgres)] -- archive_command, co <=60 s --> W[WAL-G]
  T[app-backup.timer, co godzinę] --> BASE[kopia bazowa co 24 h]
  T --> DUMP[pg_dump co 7 dni]
  W --> P["B2: pitr/ (14 dni)"]
  BASE --> P
  DUMP --> L["B2: ltr/ (12 miesięcy)"]
  P & L -. odtworzenie z kluczem z KeePassXC .-> R[app-backup restore / restore-dump]
```

Klucz B2 na VPS-ie może tylko czytać i zapisywać. Nie usunie kopii ani nie zmieni reguł retencji, więc przejęty serwer
nie zniszczy historii. Co 6 godzin GitHub Actions sprawdza buckety z zewnątrz (`backup-audit.yml`) i alarmuje, gdy coś
ukryto, nadpisano albo kopie przestały powstawać. Szczegóły: [ADR-0012](docs/adr/0012-app-database-backups-with-wal-g-on-b2.md).

## Szybki start

Wymagania: Linux, `terraform`, `uv`, `gh`, `jq`, Docker (przez `sudo`), konta Hetzner, Cloudflare, Backblaze i Grafana
Cloud. Pełna procedura od zera, łącznie z kopiami i tokenami: [SETUP.md](SETUP.md).

```bash
# 1. Coolify lokalnie (raz)
coolify/init-env.sh && (cd coolify && sudo docker compose up -d)

# 2. Serwer, bucket i klucz B2 dla nowej apki: wpis w terraform/terraform.tfvars, potem
terraform -chdir=terraform apply

# 3. Baseline na VPS-ie: Docker, Alloy, backup, wpis w Coolify
cd ansible && uv run ansible-playbook baseline.yml -l <nazwa>

# 4. Repo z szablonu, DNS, baza, webhook i pierwszy deploy
uv run ansible-playbook new-app.yml -l <nazwa>
```

Apka jest potem pod `https://<nazwa>-app.example.com`. Wymagania wobec apki: [APP_CONTRACT.md](APP_CONTRACT.md).

Najczęstsze czynności:

| Co | Jak |
|---|---|
| nowa wersja apki | `git push` do `main` w repo apki |
| stan kopii | `ssh root@<ip> app-backup status` albo panel "Backup" w Grafanie |
| odtworzenie bazy | [SETUP.md, "Odtworzenie bazy apki"](SETUP.md#odtworzenie-bazy-apki) |
| nowy PC | [SETUP.md, "Nowy PC, gdy jest kopia"](SETUP.md#nowy-pc-gdy-jest-kopia) |

## Struktura

```text
.
├── terraform/            serwery, zapory, buckety i klucze B2; stan w B2
│   └── modules/          app-vps (serwer + zapora), app-backup (bucket + klucz)
├── ansible/
│   ├── baseline.yml      konfiguracja każdego VPS-a
│   ├── new-app.yml       nowa apka od repo do pierwszego deployu
│   ├── roles/            docker, alloy, coolify_server, backup, new_app
│   └── tests/            testy offline na atrapach API + test app-backup na prawdziwym Postgresie
├── coolify/              compose Coolify i tunelu, ustawienia Dockera, testy konfiguracji
├── backup/               codzienna kopia bazy Coolify (restic -> B2) i jej odtworzenie
├── grafana/              wspólny dashboard apek
├── .github/workflows/    app-ci.yml (wspólne CI app-*), backup-audit.yml (audyt kopii z zewnątrz)
├── specs/                specyfikacja, plan, research i wyniki prób każdej zmiany
├── docs/adr/             decyzje architektoniczne
├── SETUP.md              odtworzenie wszystkiego od zera
├── APP_CONTRACT.md       co musi spełniać apka
└── CHANGELOG.md          historia zmian
```

Katalogi z własnymi zasadami mają `NOTES.md` (pułapki, konwencje, sposób testowania).

## Jak prowadzony jest projekt

- **Zmiana = issue -> specyfikacja -> plan -> zadania -> PR.** Każda większa zmiana ma folder w [`specs/`](specs/) z
  `spec.md`, `plan.md`, `research.md`, kontraktami i `quickstart.md` z wynikami prób na żywym serwerze.
- **Decyzje** w [`docs/adr/`](docs/adr/). Decyzja zastąpiona nie znika, tylko dostaje status *Superseded*.
- **Commity** według [Conventional Commits](https://www.conventionalcommits.org), jeden commit na zadanie.
  Gałęzie `issue-<numer>`. Do `main` tylko przez PR.
- **Historia** w [CHANGELOG.md](CHANGELOG.md) ([Keep a Changelog](https://keepachangelog.com/pl/1.1.0/)).
- **Testy** bez dostępu do prawdziwych usług:

  ```bash
  ansible/tests/offline.sh          # Ansible, inwentarz, new-app.yml na atrapach API
  coolify/tests/config.sh           # compose i trasy tunelu
  backup/tests/offline.sh           # kopia bazy Coolify
  ```

- **Sekrety** nigdy w Gicie w postaci jawnej: Ansible Vault, `terraform.tfvars` i `.env` poza repo, klucze
  prywatne tylko w KeePassXC. Lista tokenów z datami ważności: [SETUP.md, "Tokeny"](SETUP.md#tokeny).

## Status

| Issue | Zakres | Stan |
|---|---|---|
| [#1](https://github.com/rootsher/ops-stack/issues/1) | Terraform: VPS i zapora w Hetzner | gotowe |
| [#2](https://github.com/rootsher/ops-stack/issues/2) | Coolify lokalnie + Cloudflare Tunnel | gotowe |
| [#3](https://github.com/rootsher/ops-stack/issues/3) | Ansible: wspólny baseline VPS | gotowe |
| [#5](https://github.com/rootsher/ops-stack/issues/5) | Grafana Cloud + Alloy, podział na apki | gotowe |
| [#9](https://github.com/rootsher/ops-stack/issues/9) | Szablon apki, wspólne CI, `new-app.yml` | gotowe |
| [#4](https://github.com/rootsher/ops-stack/issues/4) | Kopie Postgresa PITR + LTR na B2 | sprawdzone na `demo`, w PR |

Świadomie odłożone: Cloudflare Access na tunelu, Authenticated Origin Pulls, własne reguły WAF, alerty per apka,
automatyczne próby odtwarzania.
