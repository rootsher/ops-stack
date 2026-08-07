# Research: Coolify lokalnie + Cloudflare Tunnel

Źródła: kod Coolify w tagu `v4.7.10` (pliki compose, `scripts/install.sh`,
`routes/webhooks.php`, kontroler `Webhook/Github.php`, `ProductionSeeder.php`), tagi obrazów na
Docker Hub, stan maszyny `ops-stack` z 2026-08-03.

## 1. Silnik kontenerów

- **Decision**: zwykły Docker (`moby-engine` + `docker-compose` z Fedory), obsługiwany przez
  `sudo`, bez dodawania operatora do grupy `docker`. Wybór operatora z 2026-08-03.
- **Rationale**: Coolify wspiera Dockera. Wsparcie Podmana to otwarta od 2024 prośba
  (<https://github.com/coollabsio/coolify/discussions/3137>); opisane tam uruchomienia wymagały
  obejść. Grupa `docker` dawałaby każdemu procesowi operatora roota bez hasła.
- **Zabezpieczenia**: `daemon.json` z domyślną publikacją na `127.0.0.1`, także dla sieci Compose
  (`default-network-opts`; samo `ip` dotyczy tylko sieci domyślnej). SELinux włącza już usługa
  Dockera z Fedory, a powtórzenie opcji w pliku blokuje start demona. Gniazdo
  Dockera nie jest montowane do kontenerów (produkcyjny compose Coolify też go nie montuje).
- **Alternatives considered**: Podman rootless (brak wsparcia, ryzyko przy aktualizacjach);
  Docker rootless (brak demona root, ale więcej konfiguracji i zgodność do sprawdzenia).
- **Do potwierdzenia uruchomieniem**: start pod SELinux, uprawnienia wolumenów (proces Coolify
  działa jako uid 9999), brak wpływu na firewalld i tunel `pc`.

## 2. Sposób instalacji Coolify

- **Decision**: własny `compose.yaml` na podstawie upstreamowych `docker-compose.yml` i
  `docker-compose.prod.yml`; dane w nazwanych wolumenach zamiast `/data/coolify`.
- **Rationale**: instalator wymaga roota, nadpisuje `/etc/docker/daemon.json`, generuje klucz i
  dopisuje go do `~/.ssh/authorized_keys` roota. Upstream publikuje też porty na wszystkich
  interfejsach (`8000`, `6001`, `6002`); tu każdy dostaje prefiks `127.0.0.1`.
- **Skutek**: seeder tworzy serwer `localhost` bez klucza, więc jest nieosiągalny. To pożądane:
  aplikacje nie mogą trafić na tę maszynę.
- **Alternatives considered**: oficjalny instalator (zbyt szerokie zmiany w systemie).

## 3. Filtrowanie ścieżek

- **Decision**: tunel zarządzany lokalnie, reguły `ingress` w repo: dokładny regex ścieżki ->
  `http://coolify:8080`, reguła końcowa `http_status:404`.
- **Rationale**: trasy są w Gicie i dają się sprawdzić offline przez
  `cloudflared tunnel ingress validate` oraz `ingress rule`. Nie trzeba dodatkowego proxy.
- **Alternatives considered**: tunel zarządzany z panelu (trasy poza repo); osobny nginx
  (dodatkowy komponent); dopisanie trasy do tunelu `pc` (miesza zdalny dostęp z CD).

## 4. Rodzaj webhooka

- **Decision**: webhook ręczny per repo, `POST /webhooks/source/github/events/manual`.
- **Rationale**: kontroler porównuje HMAC-SHA256 treści z `X-Hub-Signature-256` przez
  `hash_equals`; brak sekretu w aplikacji to odrzucenie. Podpis jest sprawdzany przed stanem
  serwera, więc test podpisu nie wymaga działającego VPS. Samą aplikację da się jednak utworzyć
  tylko, gdy Coolify ma serwer uznany za dostępny: VPS albo `localhost` tuż po starcie, zanim
  sprawdzanie połączenia go odznaczy.
- **Uwaga**: `ping`, nieobsługiwane zdarzenia i usunięcie brancha dostają odpowiedź przed
  weryfikacją podpisu, ale nie uruchamiają deployu. Testy oceniają treść odpowiedzi i brak
  nowego deployu, nie sam kod HTTP.
- **Alternatives considered**: GitHub App (więcej konfiguracji i uprawnień; druga ścieżka do
  wystawienia). Można dodać później jedną regułą.

## 5. Domena

- **Decision**: domena nie występuje w plikach `coolify/`; podaje się ją raz, przy tworzeniu
  rekordu DNS tunelu. `compose.tunnel.yaml` jest włączany dopiero wtedy.
- **Rationale**: decyzja operatora (Clarifications): domeny jeszcze nie było. Od 2026-08-03 używana jest
  `example.com`: `hooks.` dla webhooków i `<nazwa>-app.` dla apek.
- **Alternatives considered**: `trycloudflare.com` (adres zmienia się przy każdym starcie).

## 6. Sekrety

- **Decision**: `init-env.sh` losuje wartości do `.env` z prawami `0600` i odmawia nadpisania;
  compose używa składni `${ZMIENNA:?}`, więc brak wartości przerywa start.
- **Rationale**: te same zmienne generuje instalator upstream. Nadpisanie `APP_KEY`
  zniszczyłoby dostęp do zaszyfrowanych danych.
- Certyfikat konta z `cloudflared tunnel login` ma szersze uprawnienia niż sam tunel; po
  założeniu tunelu i rekordu DNS operator go usuwa.
