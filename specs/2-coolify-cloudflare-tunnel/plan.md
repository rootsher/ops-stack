# Implementation Plan: Coolify lokalnie w ops-stack + publiczny endpoint na webhooki z GitHub

**Branch**: `issue-2` | **Date**: 2026-08-03 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `/specs/2-coolify-cloudflare-tunnel/spec.md`

## Summary

Nowy katalog `coolify/` z plikami compose uruchamia na maszynie `ops-stack` przypiętą wersję
Coolify (z Postgresem i Redisem), dostępną tylko na `127.0.0.1`. Osobny, opcjonalny plik
compose dokłada `cloudflared` z nowym tunelem, który przepuszcza dokładnie jedną ścieżkę:
webhook GitHuba. Wszystko inne dostaje 404 już w `cloudflared`, zanim dotrze do Coolify.
Silnikiem jest zwykły Docker z repozytorium Fedory, obsługiwany przez `sudo`. Aplikacje są
wdrażane przez SSH na VPS z issue #1, nigdy na tę maszynę.

## Technical Context

**Language/Version**: Compose (YAML), Bash

**Primary Dependencies**: Coolify `4.7.10`, `postgres:15-alpine`, `redis:7-alpine` (wersje
wymagane przez to wydanie Coolify), `cloudflared` `2026.11.1`; wszystkie obrazy przypięte
digestem. Na hoście: `moby-engine` i `docker-compose` z repozytorium Fedory.

**Storage**: nazwane wolumeny Dockera na bazę, Redis i dane Coolify (klucze SSH, kopie);
sekrety w `coolify/.env` i pliku poświadczeń tunelu, oba poza Gitem, prawa `0600`

**Testing**: test offline konfiguracji (porty, trasy tunelu, brak sekretów), test podpisu
webhooka na działającym Coolify, manualny scenariusz end-to-end w `quickstart.md`

**Target Platform**: Fedora 44 (SELinux enforcing, firewalld); cel wdrożeń: VPS Ubuntu 24.04

**Project Type**: konfiguracja infrastruktury, bez kodu aplikacji

**Performance Goals**: deploy rusza do 60 s od pusha (SC-001)

**Constraints**: zero portów poza `127.0.0.1`; operator nie należy do grupy `docker`; istniejący
tunel `pc`, usługa systemowa `cloudflared.service` i strefa firewalld `remote` pozostają
nietknięte. Docker dodaje własne interfejsy i reguły zapory; poza nimi firewall się nie zmienia

**Scale/Scope**: jeden operator, kilka do kilkunastu apek

## Najważniejsze decyzje

Uzasadnienia i odrzucone warianty są w [research.md](./research.md).

1. **Zwykły Docker przez `sudo`** (decyzja operatora, 2026-08-03). To silnik wspierany przez
   Coolify; wsparcie Podmana jest nadal otwartą prośbą. Demon działa jako root, więc ryzyko
   ograniczają: brak operatora w grupie `docker`, gniazdo tylko lokalne i niemontowane do
   kontenerów, brak trybu uprzywilejowanego, izolacja SELinux i domyślny adres publikacji
   `127.0.0.1` w `daemon.json`. Polecenia z `sudo` uruchamia operator.
2. **Własne pliki compose zamiast instalatora Coolify.** Instalator działa jako root, zmienia
   konfigurację Dockera i dopisuje klucz SSH Coolify do `authorized_keys` roota. Pomijamy to
   wszystko, przez co wpis `localhost` w Coolify celowo nie działa.
3. **Osobny tunel z trasami w repo.** Jedyna przepuszczana ścieżka to
   `/webhooks/source/github/events/manual`, dopasowana dokładnie. Reguła nie zawiera nazwy
   hosta, więc domena pozostaje parametrem używanym tylko przy zakładaniu rekordu DNS.
4. **Webhook per repo z sekretem, bez GitHub App.** Coolify liczy HMAC-SHA256 z treści żądania
   i porównuje z nagłówkiem `X-Hub-Signature-256`. Pusty sekret też oznacza odrzucenie.
5. **Automatyczne aktualizacje Coolify wyłączone.** Nową wersję wprowadza zmiana w repo.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **I. Prostota**: PASS. Brak dodatkowego reverse proxy (filtruje sam `cloudflared`), brak
  ról, szablonów i automatycznego startu. Tunel jest osobnym plikiem, bo do czasu zakupu
  domeny Coolify musi działać bez niego.
- **II. Zmiany weryfikowalne**: PASS. Każde wymaganie ma test skryptowy albo krok w
  `quickstart.md`. Kroki zależne od domeny i VPS są jawnie oznaczone jako czekające.
- **III. Jawność decyzji**: PASS. Decyzje w `research.md` i opisie PR; `NOTES.md` repo
  dostanie opis katalogu i pułapek.

Wynik po fazie projektowej: bez zmian, brak naruszeń.

## Project Structure

### Documentation (this feature)

```text
specs/2-coolify-cloudflare-tunnel/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/public-endpoint.md
└── tasks.md                  # powstaje po akceptacji planu
```

### Source Code (repository root)

```text
coolify/
├── compose.yaml              # Coolify + Postgres + Redis, porty tylko na 127.0.0.1
├── compose.tunnel.yaml       # cloudflared; dołączany, gdy istnieje domena
├── cloudflared.yml           # trasy: jedna ścieżka webhooka, reszta 404
├── .env.example              # nazwy zmiennych bez wartości
├── host/daemon.json          # ustawienia Dockera: 127.0.0.1, SELinux, limit logów
├── init-env.sh               # jednorazowo generuje .env; nie nadpisuje istniejącego
├── tests/
│   ├── config.sh             # offline: porty, trasy tunelu, sekrety poza Gitem
│   └── webhook-signature.sh  # żywy Coolify: brak / zły / poprawny podpis
├── .gitignore                # .env, poświadczenia tunelu
└── NOTES.md                 # opis katalogu i pułapki
NOTES.md                     # aktualizacja sekcji statusu i decyzji
```

**Structure Decision**: jeden katalog `coolify/` obok `terraform/`. Po akceptacji planu
zmieniono też `terraform/`: porty 80/443 tylko z Cloudflare i klucz SSH Coolify na nowych VPS-ach.

## Kolejność i zakres weryfikacji

| Etap | Co sprawdza | Czego wymaga |
|---|---|---|
| 1. Offline | porty, trasy, brak sekretów w Gicie | niczego poza `cloudflared` i compose |
| 2. Lokalnie | start, trwałość danych, panel tylko lokalnie, odrzucanie złych podpisów | instalacji Dockera (sudo, operator) |
| 3. VPS | deploy testowej apki; apka działa po wyłączeniu Coolify i tunelu | VPS z Terraform (koszt, operator) i domeny w Cloudflare |
| 4. End-to-end | push do GitHuba wyzwala deploy przez publiczny adres | domeny w Cloudflare |

PR można otworzyć po etapach 1 i 2. Etapy 3 i 4 pozostaną w nim jako niewykonane, dopóki
operator nie postawi VPS i nie doda domeny. Dlatego PR nie powinien zamykać issue przed
etapem 4: użyje `Refs #2`, a `Closes #2` dopiero, gdy etap 4 przejdzie.

## Ryzyka

- **Utrata `APP_KEY` z `.env`** uniemożliwia odczyt sekretów i kluczy SSH zapisanych w bazie
  Coolify. Operator zapisuje kopię poza tą maszyną; backup Coolify jest poza zakresem.
- **Coolify ma klucze SSH roota do VPS-ów apek.** Dlatego panel nie wychodzi poza
  `127.0.0.1`, a tunel nie przepuszcza logowania ani API.
- **Docker działa jako root.** Ucieczka z kontenera przez lukę w Dockerze lub jądrze może dać
  roota na tej maszynie. Ryzyko przyjęte; wymaga aktualizowania systemu i Dockera.
- **Docker zmienia reguły zapory.** Przed instalacją i po niej porównujemy strefy firewalld i
  stan tunelu `pc`; `quickstart.md` zawiera cofnięcie instalacji.
- **Zdarzenie "ping" z GitHuba dostaje odpowiedź bez sprawdzenia sekretu.** Zielony ping nie
  dowodzi poprawnej konfiguracji; dowodem jest dopiero push.
- **Do VPS-a może się zalogować tylko Coolify.** Terraform wgrywa wyłącznie jego klucz. Dostęp
  operatora i Ansible trzeba dodać w issue #3.

## Complexity Tracking

Brak naruszeń do uzasadnienia.
