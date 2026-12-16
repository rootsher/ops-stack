# Data Model: Usługi apki

## Usługa apki (plik `docker-compose.yml` w repo apki)

| Usługa | Rola | Port | Domena w Coolify | Uwagi |
|---|---|---|---|---|
| `web` | brama (Caddy) | 3000 | tak, jedyna | healthcheck `/api/health`, nie root; jedyna znana ops-stack |
| `next` | strona (Next.js) | 3000 w sieci apki | nie | uruchamia migracje; dodaje zadania |
| `worker` | zadania i crony (pg-boss) | brak | nie | proces główny + N procesów |
| `realtime` | WebSockety (socket.io) | 3001 w sieci apki | nie | jeden proces |

Zasady: żadna usługa nie publikuje portów na hoście, nie ustawia `scale` ani `deploy.replicas` > 1, nie
używa `network_mode: host`. Wszystkie dostają wszystkie zmienne apki.

## Zadanie (`pgboss.job`, zarządzane przez pg-boss)

- Pola istotne dla nas: `name` (kolejka), `state`, `created_on`, `started_on`, `completed_on`, `data`.
- Stany: `created` -> `active` -> `completed` | `retry` -> `active` ... | `failed`; `cancelled`.
- `active` po `expire_seconds` bez zakończenia: traktowane jak błąd, ponawiane do `retry_limit`.
- `data` nigdy nie trafia do logów, metryk ani spanów.

## Harmonogram (`pgboss.schedule`)

- Klucz: nazwa kolejki (jeden harmonogram na kolejkę w szablonie), wyrażenie cron, strefa `UTC`,
  polityka `missed: once`.
- Jedno zadanie na termin niezależnie od liczby instancji (klucz singleton wystąpienia).

## Lista kolejek (kod `src/jobs/index.ts`)

| Pole | Typ | Opis |
|---|---|---|
| `name` | string | nazwa kolejki, `[a-z0-9-]` |
| `concurrency` | int >= 1 | `localConcurrency` w jednym procesie |
| `handler` | funkcja | obsługa jednego zadania |
| `cron` | string, opcjonalne | wyrażenie cron (UTC) |
| `expireInSeconds`, `retryLimit` | int, opcjonalne | nadpisują domyślne |

## Ustawienia workera (zmienne w Coolify)

| Zmienna | Domyślnie | Opis |
|---|---|---|
| `WORKER_MIN` | 1 | minimalna liczba procesów |
| `WORKER_MAX` | `WORKER_MIN` | maksymalna; `MIN = MAX` wyłącza autoskaler |
| `WORKER_SCALE_UP_QUEUED` | 10 | czekające zadania na proces, powyżej których dochodzi proces |

## Statystyki kolejek (`monitoring.pgboss_stats()`)

Zwraca wiersze `(queue text, state text, jobs bigint)` i `(queue, 'oldest_waiting_seconds', ...)`; dokładny
kształt w [contracts/queue-telemetry.md](contracts/queue-telemetry.md).
