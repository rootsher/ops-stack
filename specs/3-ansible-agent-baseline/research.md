# Research: wspólny zestaw agentów na VPS apki

Źródła z 2026-08-03: kod Coolify w tagu `v4.7.10` (`routes/api.php`, `Api/ServersController.php`,
`ValidateServer.php`, `InstallDocker.php`, `ValidateAndInstallServerJob.php`,
`ValidatePrerequisites.php`), indeksy pakietów Dockera i Grafany, PyPI, dokumentacja
`loki.source.journal` z tagu Alloy `v1.22.1`.

## 1. Uruchamianie Ansible

- **Decision**: `ansible-core` przypięty w `pyproject.toml` i `uv.lock`, uruchamiany przez `uv run`.
- **Rationale**: `uv` już jest na maszynie, nie trzeba `sudo`, a wersja jest powtarzalna.
- **Alternatives considered**: pakiet z Fedory (2.20, zmienia się z systemem); pełny pakiet `ansible`
  (setki zbędnych kolekcji).

## 2. Inwentarz i nazwa apki

- **Decision**: skrypt `inventory.sh` zamienia `terraform output -json apps` na inwentarz; klucz mapy
  jest nazwą hosta i wartością etykiety `app`. Apkę wybiera się przez `-l`.
- **Rationale**: jedno źródło nazw i adresów. Nieznana nazwa kończy się błędem Ansible przed
  połączeniem z serwerem.
- **Alternatives considered**: ręczny plik inwentarza (drugie miejsce do aktualizacji).

## 3. Rejestracja w Coolify

- **Decision**: moduł `uri` wykonywany lokalnie: `GET /servers`, potem `POST /servers` albo
  `PATCH /servers/{uuid}` i `POST /servers/{uuid}/host-key/reset`, na końcu
  `POST /servers/{uuid}/validate` z `install: true` i odczyt `is_reachable` oraz `is_usable`.
- **Rationale**: Coolify nie ma agenta instalowanego na serwerze, wszystko robi przez SSH. Samo
  `validate` nie uruchamia proxy; robi to wariant z `install`. Docker jest już wtedy
  zainstalowany, więc Coolify go nie instaluje i nie zmienia `daemon.json`.
- **Klucz hosta**: API przyjmuje `ssh_host_key`. Ansible podaje klucz odczytany z serwera, więc
  Coolify nie ufa na ślepo pierwszemu połączeniu. Odczyt serwera zwraca odciski, po których widać
  zmianę.
- **Bez duplikatów**: wpis wyszukuje się po nazwie. Po odtworzeniu VPS zostaje ten sam wpis z nowym
  adresem, więc aplikacje zachowują konfigurację.
- **Wymagania na serwerze**: `git`, `curl`, `jq`, Docker co najmniej 24.
- **Token**: `read`, `write`, `deploy` (`deploy` wymaga walidacja z `install`). API trzeba
  jednorazowo włączyć w panelu. Tunel przepuszcza tylko ścieżkę webhooka, więc API nie jest
  widoczne z internetu.
- **Alternatives considered**: ręczne dodanie w panelu (łamie FR-003); wpis wprost do bazy Coolify.

## 4. Docker

- **Decision**: pakiety z repo Dockera w przypiętej wersji; `daemon.json` z `log-driver: journald` i
  `live-restore: true`, zapisany przed pierwszym startem.
- **Rationale**: Coolify użyłby skryptu z internetu, zawsze w najnowszej wersji. `live-restore`
  utrzymuje kontenery podczas restartu demona.
- **Alternatives considered**: instalacja przez Coolify (bez kontroli wersji); pakiet z Ubuntu.

## 5. Logi

- **Decision**: sterownik `journald` i jedno źródło `loki.source.journal`. Użytkownik `alloy` należy
  tylko do grup `adm` i `systemd-journal`. Dziennik ma limit 1 GB.
- **Rationale**: `loki.source.docker` wymaga gniazda Dockera, a dostęp do niego oznacza roota.
  `docker logs` i podgląd w Coolify nadal działają. Coolify ustawia własny sterownik tylko przy
  włączonym "log drain", którego nie używamy.
- **Etykiety**: nazwa kontenera w Coolify zmienia się przy każdym deployu, więc trafia do metadanych
  wpisu, a nie do etykiety. Inaczej liczba strumieni rosłaby bez końca.
- **Alternatives considered**: gniazdo Dockera; czytanie plików `json-file` (wymaga roota).

## 6. Metryki

- **Decision**: `prometheus.exporter.unix` z listą potrzebnych kolektorów, odczyt co 60 s.
- **Rationale**: domyślny zestaw wysyła dużo zbędnych serii; limit na VPS to 1000 (SC-007).
- **Alternatives considered**: cAdvisor w Alloy (root i gniazdo Dockera, dużo serii). Jedna apka na
  VPS sprawia, że metryki serwera wystarczają.

## 7. Wysyłka do Grafana Cloud

- **Decision**: istniejący stack, osobny token `metrics:write` + `logs:write`, wspólny dla VPS-ów; na
  serwerze w pliku czytelnym tylko dla roota i grupy `alloy`. Panel Alloy tylko na `127.0.0.1`.
- **Rationale**: token per apka wymagałby ręcznego kroku w Grafanie przy każdej nowej apce.
- **Dowód działania**: po starcie playbook czeka, aż lokalne liczniki Alloy pokażą przyjęte próbki i
  wpisy. Zły token kończy przebieg błędem, zamiast cicho gubić dane.
- **Alternatives considered**: token per apka (lepsza izolacja, więcej ręcznej pracy).

## 8. Dashboard

- **Decision**: `grafana/app-dashboard.json` importowany ręcznie. Zmienna `$app` pochodzi z wartości
  etykiety `app`, a źródła danych też są zmiennymi.
- **Rationale**: nowa apka pojawia się na liście sama. Importu wymaga tylko zmiana dashboardu.
- **Alternatives considered**: provider Grafany w Terraform (dodatkowy token z prawem zapisu).

## 9. Dostęp SSH

- **Decision**: osobny klucz `~/.ssh/id_ed25519_vps` z hasłem, używany przez `ssh-agent`; publiczna
  część idzie do Terraform jako `operator_ssh_public_key`. Logowanie jako `root`, hasła wyłączone.
- **Rationale**: klucz Coolify zostaje wyłącznie w Coolify. Osobny użytkownik z `sudo` bez hasła nie
  dawałby realnej ochrony, bo Coolify i tak potrzebuje roota.
- **Klucz hosta**: `StrictHostKeyChecking=accept-new`. Po odtworzeniu VPS operator świadomie usuwa
  stary wpis przez `ssh-keygen -R <ip>`.

## 10. Sekrety

- **Decision**: `ansible/secrets.yml` zaszyfrowany Ansible Vault, poza Gitem, hasło podawane przy
  uruchomieniu. Zadania z sekretami mają `no_log`.
- **Rationale**: token Coolify daje pośrednio roota na każdym VPS. Z tego samego powodu
  `coolify/.env` należy do roota.

## 11. Backup

- **Decision**: poza zakresem, całość w #4 (decyzja operatora).
- **Rationale**: Postgres archiwizuje WAL poleceniem uruchamianym w kontenerze bazy, więc program na
  samym VPS byłby nieużyteczny. Harmonogram nie może działać w Coolify, bo backup zależałby od
  `ops-stack`.
