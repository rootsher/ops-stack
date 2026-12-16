# Implementation Plan: Usługi apki: compose z bramą, worker, realtime i zaślepka na czas wdrożenia

**Branch**: `issue-11` | **Date**: 2026-12-16 | **Spec**: [spec.md](./spec.md)

## Summary

Apka przestaje być jednym kontenerem. Repo apki opisuje swoje usługi w `docker-compose.yml`, a ops-stack zna
tylko usługę `web` na porcie 3000.

Powstają cztery rzeczy:

1. **ops-stack, przebieg `new-app.yml`**: aplikacja w Coolify jako compose (domena tylko dla `web`, sieć z
   bazą). Istniejąca aplikacja z `Dockerfile` jest przestawiana w miejscu (`PATCH`), bez usuwania, więc
   `DATABASE_URL` i webhook zostają.
2. **ops-stack, baseline VPS**: zaślepka 503 w Traefiku (kontener obok proxy, router o najniższym
   priorytecie) oraz statystyki kolejek pg-boss z bazy (`monitoring.pgboss_stats()` i zapytanie w Alloy).
3. **`app-template`**: usługi `web` (Caddy), `next`, `worker` (pg-boss, `node:cluster`, autoskaler),
   `realtime` (socket.io z adapterem Postgresa), przykładowe zadanie, cron i powiadomienie. Wspólne CI
   sprawdza kontrakt przez bramę.
4. **Observability i dokumentacja**: panele zadań i realtime, panele HTTP bez WebSocketów, nowy ADR,
   `APP_CONTRACT.md`, README z diagramami.

Na końcu `demo` przechodzi na nowy układ i według `quickstart.md` sprawdzane są kryteria sukcesu.

## Technical Context

**Język i wersje**: TypeScript na Node 24 (jak dziś w szablonie), Next.js 16, PostgreSQL 18. W ops-stack
Ansible (`ansible-core` z `uv.lock`), Jinja, Bash, SQL (PL/pgSQL), konfiguracja Alloy, JSON dashboardu.

**Zależności (nowe)**: w szablonie `pg-boss@12.42.1`, `socket.io@4.8.4`, `socket.io-client@4.8.4`,
`@socket.io/postgres-adapter@0.5.0`, `@socket.io/postgres-emitter@0.1.1`,
`@opentelemetry/instrumentation-socket.io@0.73.1`; obraz `caddy` (tag i digest przypięte w planie zadań)
dla bramy i zaślepki. W ops-stack nic nowego poza obrazem zaślepki.

**Przechowywanie**: zadania i harmonogramy w bazie apki (schemat `pgboss`), załączniki socket.io w tabeli
adaptera. Backup bez zmian (WAL-G obejmuje całą bazę).

**Testy**:
- `ansible/tests/offline.sh`: render konfiguracji (Alloy z zapytaniem pg-boss, plik dynamiczny Traefika,
  compose proxy), `tests/new-app.sh` z atrapami Coolify rozszerzonymi o compose i `PATCH`.
- Test SQL funkcji `pgboss_stats()` na prawdziwym Postgresie 18 w kontenerze (z schematem i bez).
- W szablonie Vitest: lista kolejek, autoskaler (decyzje dla danych rozmiarów kolejki), routing nazw
  zdarzeń; test integracyjny pg-boss z prawdziwym Postgresem (zadanie, cron jeden raz przy dwóch
  instancjach).
- Wspólne CI na `docker compose`.
- Na koniec `demo` według `quickstart.md` (SC-001 do SC-008).

**Środowisko**: VPS Hetzner CX23 (2 vCPU, 4 GB), Coolify 4.7.10, Traefik z Coolify.

**Ograniczenia**:
- ops-stack poza ścieżką krytyczną: zaślepka, crony i statystyki działają na VPS-ie.
- ops-stack nie zna usług apki poza `web`.
- Playbook niczego nie usuwa i sprawdza wszystko przed pierwszym zapisem.
- Limit 1000 serii metryk na apkę.
- Pliki repo bez nazw instalacji i bez typograficznych znaków.

**Skala**: jedna apka na VPS, kilka kolejek, setki połączeń WebSocket.

## Constitution Check

| Zasada | Ocena |
|---|---|
| I. Prostota | OK. Zadania w istniejącej bazie zamiast nowej usługi ze stanem. Jedna brama zamiast konfiguracji Coolify per usługa. Autoskaler domyślnie wyłączony, a wyłączony to `MIN = MAX`. Brak logowania w realtime. |
| II. Zmiany weryfikowalne | OK. Testy offline i SQL, Vitest i CI szablonu, scenariusze `quickstart.md` z mierzalnymi kryteriami na `demo`. |
| III. Jawność decyzji | OK. `research.md`; nowy ADR (compose zamiast rolling update, brama w apce, zadania w bazie, zmienne we wszystkich usługach); pułapki w `ansible/NOTES.md` i README szablonu. |

Po projekcie (Phase 1): bez zmian, bez naruszeń.

## Project Structure

### Documentation (this feature)

```text
specs/11-app-services/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── app-services.md        # kontrakt apki: compose, web, zmienne, skalowanie
│   ├── placeholder.md         # zaślepka: odpowiedź i routing
│   └── queue-telemetry.md     # pgboss_stats(), metryki, logi, atrybuty spanów
└── tasks.md
```

### Source Code

```text
ops-stack/
├── ansible/
│   ├── roles/new_app/
│   │   ├── defaults/main.yml            # compose: lokalizacja pliku, nazwa usługi web
│   │   └── tasks/{preflight,coolify}.yml # compose przy tworzeniu, PATCH z dockerfile
│   ├── roles/coolify_server/
│   │   ├── templates/proxy-compose.yml.j2      # + usługa ops-stack-placeholder
│   │   ├── templates/placeholder-dynamic.yaml.j2
│   │   ├── files/placeholder/{Caddyfile,index.html}
│   │   └── tasks/proxy.yml
│   ├── roles/db_monitor/files/app-db-monitor  # + monitoring.pgboss_stats()
│   ├── roles/alloy/templates/config.alloy.j2  # + custom query
│   ├── roles/alloy/files/pgboss-queries.yaml
│   ├── group_vars/all.yml                     # obraz zaślepki
│   └── tests/{offline.sh,new-app.sh,fakes/*,pgboss-stats.sh}
├── .github/workflows/app-ci.yml
├── grafana/app-dashboard.json
├── docs/adr/0018-app-services-in-compose.md
├── APP_CONTRACT.md, README.md, SETUP.md, CHANGELOG.md, NOTES.md, ansible/NOTES.md
└── docs/images/                               # nowe zrzuty paneli

app-template/ (osobne repo)
├── Dockerfile               # cele: build, gateway (Caddy), app (node)
├── Caddyfile
├── docker-compose.yml       # web, next, worker, realtime
├── src/jobs/                # lista kolejek, przykładowe zadanie i cron
├── src/realtime/            # serwer socket.io, emitter
├── src/worker/              # cluster, autoskaler, SIGTERM
├── worker.ts, realtime.ts
└── test/
```

**Structure Decision**: zmiany w istniejących rolach i plikach ops-stack, bez nowej roli. Kod usług w
`app-template`, który po scaleniu trafia do `app-demo` przez zwykły push.

## Kolejność i ryzyka

1. Zaślepka (baseline) najpierw: bez niej przejście `demo` na compose pokaże błędy.
2. Szablon i CI (ścieżka przejściowa w CI dla apek bez compose).
3. `new-app.yml` z compose i `PATCH`; migracja `demo` (push kodu szablonu, potem playbook).
4. Statystyki pg-boss, dashboard, dokumentacja, zrzuty.

Ryzyka do sprawdzenia na `demo`: certyfikat przy routerze zaślepki (R4), limity czasu długich połączeń
WebSocket w Traefiku i Cloudflare, czas przerwy (SC-008), `missed: 'once'` przy wdrożeniu w minucie crona.

## Complexity Tracking

Brak naruszeń.
