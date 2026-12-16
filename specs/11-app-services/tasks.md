# Tasks: Usługi apki: compose z bramą, worker, realtime i zaślepka

**Input**: `specs/11-app-services/` (spec, plan, research, data-model, contracts, quickstart)

`app-template/` oznacza osobne repo `rootsher/app-template` (klon roboczy poza ops-stack), `app-demo/` repo
`rootsher/app-demo`.

## Phase 1: Setup

- [X] T001 Przypiąć obraz Caddy (tag i digest) dla zaślepki i bramy w `ansible/roles/coolify_server/defaults/main.yml` (obok obrazu Traefika); ten sam tag w `app-template/Dockerfile` (cel `gateway`)

## Phase 2: Zaślepka na VPS (US2, przed przejściem na compose)

**Cel**: VPS odpowiada 503 z zaślepką, gdy `web` nie działa ([contracts/placeholder.md](contracts/placeholder.md)).

**Test niezależny**: krok 1 z `quickstart.md`.

- [X] T002 [US2] Strona i konfiguracja zaślepki w `ansible/roles/coolify_server/files/placeholder/{Caddyfile,index.html}` (503, `Retry-After: 15`, `Cache-Control: no-store`, nie root, bez zasobów zewnętrznych)
- [X] T003 [US2] Usługa `ops-stack-placeholder` w `ansible/roles/coolify_server/templates/proxy-compose.yml.j2`, plik dynamiczny `templates/placeholder-dynamic.yaml.j2`, kopiowanie plików w `tasks/proxy.yml` (zmiana plików bez restartu proxy, gdy compose bez zmian)
- [X] T004 [US2] Sprawdzenia renderu (compose proxy, router `priority: 1`, nagłówki) w `ansible/tests/offline.sh`

## Phase 3: Szablon z usługami (US1, US3, US4)

**Cel**: `app-template` z `web`, `next`, `worker`, `realtime` spełnia [contracts/app-services.md](contracts/app-services.md).

**Test niezależny**: zielone CI szablonu na gałęzi `issue-11`.

- [X] T005 [US3] `app-template/Dockerfile` z celami `build`, `gateway`, `app`; bundle `worker.cjs`, `realtime.cjs` (esbuild); `app-template/Caddyfile` według research R7; `app-template/docker-compose.yml` (usługi z data-model.md "Usługa apki", healthcheck `web`, `depends_on`)
- [X] T006 [US1] pg-boss w `app-template/src/jobs/` (lista kolejek z data-model.md "Lista kolejek", `localConcurrency`, harmonogram `missed: 'once'`, log zadania z contracts/queue-telemetry.md), `boss.send` z `next`, przykładowe zadanie i cron
- [X] T007 [US1] Proces główny workera w `app-template/src/worker/` i `worker.ts`: `node:cluster`, zmienne z data-model.md "Ustawienia workera" (`WORKER_MIN`, `WORKER_MAX`, `WORKER_SCALE_UP_QUEUED`), autoskaler, SIGTERM, wyjście przy padnięciu procesu; testy decyzji autoskalera
- [X] T008 [US4] Realtime w `app-template/src/realtime/` i `realtime.ts`: socket.io z adapterem Postgresa, sprawdzanie `Origin`, pokój połączenia, emitter w `next` i `worker`, logi i stan co 60 s; klient i przykład powiadomienia na stronie
- [X] T009 [US5] Telemetria w szablonie: atrybut `app.role` w `src/instrumentation-node.ts` i w workerze/realtime, instrumentacja socket.io, spany pg-boss
- [X] T010 [US1] Testy integracyjne z Postgresem w `app-template/test/`: zadanie wykonane, cron raz przy dwóch instancjach, pula połączeń
- [X] T011 [US3] Wspólne CI `.github/workflows/app-ci.yml`: ścieżka compose (kontrakt przez `web`, nie root w każdej usłudze, zły `DATABASE_URL`, zatrzymana baza) i ścieżka przejściowa bez compose; `README.md` szablonu
- [X] T012 [US3] Zielone CI szablonu na gałęzi `issue-11` (CI wskazuje na `@issue-11` ops-stack na czas próby)

## Phase 4: `new-app.yml` na compose (US3)

**Cel**: przebieg zakłada lub przestawia aplikację na compose bez usuwania.

**Test niezależny**: `ansible/tests/new-app.sh` na atrapach.

- [X] T013 [US3] `ansible/roles/new_app/defaults/main.yml` i `tasks/coolify.yml`: tworzenie jako `dockercompose` (research R1), `PATCH` z `dockerfile` (R3), healthcheck z pliku compose, `connect_to_docker_network`
- [X] T014 [US3] `tasks/preflight.yml`: repo apki ma `docker-compose.yml` z usługą `web` przed przestawieniem; odmowa przy nieznanym `build_pack`
- [X] T015 [US3] Atrapy i przypadki w `ansible/tests/fakes/{server.py,coolify-fields.json,verify.py}` i `ansible/tests/new-app.sh`: nowa apka compose, przestawienie, drugi przebieg `changed=0`, brak compose w repo

## Phase 5: Statystyki kolejek i dashboard (US5)

**Cel**: stan kolejek z bazy i panele ([contracts/queue-telemetry.md](contracts/queue-telemetry.md)).

**Test niezależny**: `ansible/tests/pgboss-stats.sh` i render Alloy w `offline.sh`.

- [X] T016 [US5] `monitoring.pgboss_stats()` w `ansible/roles/db_monitor/files/app-db-monitor` (idempotentnie, `SECURITY DEFINER`, uprawnienia); test `ansible/tests/pgboss-stats.sh` na Postgresie 18 (z schematem pg-boss i bez)
- [X] T017 [US5] Zapytanie własne w `ansible/roles/alloy/files/pgboss-queries.yaml`, `custom_queries_config_path` i kopiowanie w roli `alloy`; sprawdzenia w `offline.sh`
- [X] T018 [US5] `grafana/app-dashboard.json`: panele kolejek (metryki), zadań i realtime (logi), panele HTTP bez `code="101"` i `/socket.io`

## Phase 6: Migracja `demo` i weryfikacja (US1-US5)

- [X] T019 `baseline.yml -l demo` (zaślepka, statystyki), krok 1 `quickstart.md`
- [X] T020 Scalenie szablonu, push kodu szablonu do `app-demo`, `new-app.yml -l demo`, kroki 2-10 `quickstart.md` z wynikami w pliku

## Phase 7: Dokumentacja (US6) i przegląd

- [X] T021 [P] [US6] `docs/adr/0018-app-services-in-compose.md`, `docs/adr/README.md`
- [X] T022 [US6] `APP_CONTRACT.md` według contracts/app-services.md; `SETUP.md`, `NOTES.md`, `ansible/NOTES.md`, `CHANGELOG.md`
- [X] T023 [US6] `README.md`: diagramy Architecture, Deploy, Observability z bramą i usługami; nowa sekcja z diagramami usług, konsumenta, crona, skalowania, realtime i wdrożenia z zaślepką; zrzuty nowych paneli w `docs/images/` (zrzuty do odświeżenia po imporcie dashboardu: lista w opisie PR)
- [X] T024 Przegląd kodu i bezpieczeństwa, poprawki

## Zależności

- T001 -> T002 -> T003 -> T004.
- T005 -> T006 -> T007; T008 po T005; T009 po T006 i T008; T010 po T007; T011 równolegle z T006-T010; T012 na końcu fazy.
- T013 -> T014 -> T015.
- T016 -> T017; T018 po T017.
- T019 po fazie 2 i 5; T020 po T012, T015, T019.
- T021-T023 po T020 (zrzuty i wyniki), T024 ostatnie.

## Strategia

MVP: fazy 2-4 (zaślepka, szablon, przebieg). Faza 5 daje widoczność, faza 6 dowodzi całości na `demo`.
