# Research: Usługi apki

Źródła: kod Coolify `v4.7.10` (`bootstrap/helpers/parsers.php`, `app/Jobs/ApplicationDeploymentJob.php`,
`app/Http/Controllers/Api/ApplicationsController.php`, `app/Models/Application.php`), paczka `pg-boss@12.42.1`
(`dist/types.d.ts`, `dist/plans.js`, `dist/timekeeper.js`, `dist/telemetry.js`), `app-template` na `main`.

## R1. Wdrożenie compose w Coolify

- **Decision**: aplikacja `build_pack: dockercompose`, `docker_compose_location: /docker-compose.yml`,
  `docker_compose_domains: [{name: web, domain: https://<nazwa>-app.<domain>}]`,
  `connect_to_docker_network: true`.
- **Rationale**: kolejność w `deploy_docker_compose_buildpack`: build obrazów, pull, potem
  `stop_running_container(force: true)` i `docker compose up -d`. Przerwa obejmuje tylko zatrzymanie i start,
  build dzieje się, gdy stara wersja działa. Domeny per usługa są w `docker_compose_domains` (walidacja
  `name`, `domain`, `redirect`). `connect_to_docker_network` dopina usługi do sieci docelowej (`coolify`), w
  której jest baza, więc host z obecnego `DATABASE_URL` działa bez zmian.
- **Alternatives considered**: `docker_compose_raw` z trybem raw (`is_raw_compose_deployment_enabled`): bez
  `container_name`, ale etykiety Traefika i sieć trzeba wpisać w repo apki, czyli domena instalacji trafia do
  repo. Odrzucone.

## R2. Repliki i zmienne

- **Decision**: brak replik; skalowanie workera w kontenerze (`node:cluster`). Zmienne apki trafiają do
  wszystkich usług.
- **Rationale**: `validateComposeServiceScale` odrzuca `scale` i `deploy.replicas` > 1. Parser dopisuje
  każdej usłudze `env_file` z `.env` Coolify (`composeEnvFilesWithCoolifyEnv`), więc `DATABASE_URL` i reszta
  są wszędzie. Zmiennej nie da się ograniczyć do jednej usługi w zwykłym trybie: kompromis do ADR.
- **Alternatives considered**: kopie usług (`worker-1..n`) w pliku: odrzucone przez operatora.

## R3. Zmiana istniejącej apki (`demo`)

- **Decision**: `new-app.yml` przy istniejącej aplikacji z `build_pack: dockerfile` zmienia ją przez
  `PATCH` na `dockercompose` (z polami z R1), jeśli repo apki ma już `docker-compose.yml`. Bez usuwania.
- **Rationale**: zachowuje aplikację, jej zmienne (`DATABASE_URL`, którego token nie odczyta) i sekret
  webhooka. Nowa aplikacja wymagałaby ręcznego przepisania `DATABASE_URL` i wymiany webhooka.
- **Alternatives considered**: usunięcie i ponowne utworzenie: playbook niczego nie usuwa, a hasło roli `app`
  jest nie do odczytania.

## R4. Zaślepka

- **Decision**: kontener `ops-stack-placeholder` (Caddy, przypięty obraz, nie root) dopisany do pliku compose
  proxy (`proxy-compose.yml.j2`), w sieci `coolify`; plik dynamiczny Traefika
  `/data/coolify/proxy/dynamic/ops-stack-placeholder.yaml`: router `HostRegexp(`.+`)` z `priority: 1` na
  `http` i `https`, usługa `http://ops-stack-placeholder:8080`. Caddy odpowiada 503 ze statyczną stroną,
  `Retry-After: 15`, `Cache-Control: no-store`.
- **Rationale**: routery z etykiet Coolify mają priorytet równy długości reguły, więc zawsze wygrywają z
  priorytetem 1. Gdy kontenery apki znikają przy wdrożeniu, zostaje tylko router zaślepki. Traefik i tak
  czyta katalog `dynamic/` (`--providers.file.directory`), a compose proxy jest już zarządzany przez rolę
  `coolify_server`, więc zaślepka żyje i restartuje się razem z proxy. Cloudflare przepuszcza 503 z
  originu bez podmiany na własną stronę (podmienia 52x).
- **Do sprawdzenia na `demo`**: czy Traefik przy braku routera apki serwuje certyfikat z `acme.json` dla
  SNI apki (Cloudflare w trybie Full (strict) odrzuci inny). Jeśli nie: drugi router zaślepki dla
  `<nazwa>-app.<domain>` z `certResolver: letsencrypt` (baseline zna nazwę i domenę).
- **Alternatives considered**: zaślepka w Cloudflare (Custom Error Pages / Worker): zależna od planu i
  konfiguracji per strefa, a 503 z originu i tak przechodzi; middleware `errors` Traefika: i tak wymaga
  usługi serwującej stronę.

## R5. pg-boss 12

- **Decision**: `pg-boss@12.42.1` przypięty. Kolejki tworzone przy starcie workera (`createQueue`),
  równoległość przez `localConcurrency`, harmonogram przez `schedule(name, cron, data, { missed: 'once' })`.
- **Rationale**:
  - `localConcurrency` w `work()` uruchamia N pętli w procesie (zamiast wielokrotnego `work()`).
  - Harmonogram: wystąpienie crona jest zapisywane z kluczem singleton, więc kilka instancji tworzy jedno
    zadanie na termin. Polityka `missed: 'once'` nadrabia jedno pominięte wystąpienie (np. w czasie
    wdrożenia); domyślna `skip` je gubi.
  - Wbudowane OpenTelemetry (`telemetry.js`): spany wysyłania i przetwarzania z propagacją kontekstu przez
    zadanie, więc ślad z `next` przechodzi do `worker` bez ręcznego `traceparent`. Metryki OTel pg-boss
    nie są używane (Alloy nie przyjmuje metryk od apek).
  - Tabela `pgboss.queue` ma liczniki (`queued_count`, `active_count`, `failed_count`,
    `ready_oldest_seconds`), ale aktualizuje je przebieg monitora w procesie pg-boss. Gdy worker leży, liczby
    stoją. Dlatego statystyki dla monitoringu liczone są na żywo z `pgboss.job` (R6).
  - LISTEN/NOTIFY (`notify: true` na kolejce) skraca opóźnienie, polling zostaje zapasem.
- **Alternatives considered**: graphile-worker (podobny model, mniej wbudowanej telemetrii); BullMQ i
  RabbitMQ: osobna usługa ze stanem, odrzucone w rozmowie.

## R6. Statystyki kolejek dla monitoringu

- **Decision**: `app-db-monitor` tworzy `monitoring.pgboss_stats()` (`SECURITY DEFINER`, właściciel
  `postgres`, `search_path = pg_catalog`, `EXECUTE` tylko dla `monitor`). Funkcja sprawdza
  `to_regclass('pgboss.job')` i przez dynamiczny SQL zwraca na kolejkę: zadania `created`, `retry`, `active`,
  nieudane w ostatniej godzinie, wiek najstarszego czekającego (sekundy). Bez schematu: pusty wynik. Alloy:
  `custom_queries_config_path` w `prometheus.exporter.postgres` z jednym zapytaniem.
- **Rationale**: rola `monitor` (`pg_monitor`) nie czyta tabel apki i nie powinna. Funkcja zwraca tylko
  liczby. Liczenie na żywo działa przy zatrzymanym workerze. Zakres stanów pomija `completed`, więc zapytanie
  nie skanuje zachowanych zakończonych zadań. Serie: 5 na kolejkę.
- **Alternatives considered**: odczyt `pgboss.queue` (stoi bez workera); metryki OTel z pg-boss (Alloy ich
  nie przyjmuje, a przy zatrzymanym workerze milkną).

## R7. Brama w apce

- **Decision**: Caddy jako `web`, obraz budowany z tego samego `Dockerfile` (cel `gateway`:
  `FROM caddy:<wersja>-alpine` + `Caddyfile`), `auto_https off`, `admin off`, `trusted_proxies static
  private_ranges`, bez access logu, `user: 65534` z `XDG_DATA_HOME`/`XDG_CONFIG_HOME` w `/tmp`.
  Healthcheck compose: `wget -qO- http://127.0.0.1:3000/api/health`.
- **Rationale**: plik usług ma być samowystarczalny po buildzie; Coolify domyślnie nie zostawia klonu repo
  (`is_preserve_repository_enabled`), więc montowanie `./Caddyfile` z repo jest kruche. Caddy przekazuje
  WebSockety i `Host` bez konfiguracji.
- **Alternatives considered**: nginx (więcej konfiguracji WebSocket), Traefik w apce (cięższy), Next.js
  custom server z socket.io (łączy procesy, które mają być osobno).

## R8. Realtime

- **Decision**: `socket.io@4.8.4` z `@socket.io/postgres-adapter@0.5.0`; w `next` i `worker`
  `@socket.io/postgres-emitter@0.1.1`. Jeden proces. Sprawdzanie `Origin` (`allowRequest`). Klient dostaje
  identyfikator połączenia i przekazuje go przy zleceniu zadania; worker emituje do pokoju tego połączenia.
  Instrumentacja `@opentelemetry/instrumentation-socket.io@0.73.1`.
- **Rationale**: adapter i emitter używają NOTIFY i tabeli załączników w bazie apki (rola `app` może ją
  utworzyć), bez Redisa. Brak logowania (Clarifications), więc adresowanie po połączeniu.
- **Alternatives considered**: `LISTEN/NOTIFY` bez socket.io (więcej własnego kodu po stronie klienta).

## R9. CI

- **Decision**: `app-ci.yml` buduje i uruchamia `docker compose` z plikiem nakładki CI (sieć z testowym
  Postgresem, `DATABASE_URL` z sekcji `environment`), sprawdza kontrakt przez `web`: oba endpointy, nie root
  w każdej usłudze, zły `DATABASE_URL` kończy start błędem, zatrzymana baza daje 503 z `/api/ready`.
  Apki bez `docker-compose.yml` w okresie przejściowym: ścieżka obecna (pojedynczy obraz).
- **Rationale**: zmiana `@main` dotyka wszystkich apek naraz; ścieżka przejściowa nie psuje apek sprzed
  migracji.
