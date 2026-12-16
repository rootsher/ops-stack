# Kontrakt: telemetria zadań i realtime

## `monitoring.pgboss_stats()`

- Właściciel `postgres`, `SECURITY DEFINER`, `SET search_path = pg_catalog`, `EXECUTE` tylko dla `monitor`
  (odebrane `PUBLIC`).
- Bez `pgboss.job`: zero wierszy.
- Wynik: `queue text, state text, jobs bigint, oldest_seconds bigint`:
  - `state` w `created`, `retry`, `active`: liczba zadań w stanie, `oldest_seconds` = wiek najstarszego
    (dla `created` i `retry` od `start_after`, gdy w przeszłości);
  - `state = failed_1h`: zadania `failed` z `completed_on` w ostatniej godzinie, `oldest_seconds` = 0.
- Tylko liczby; nigdy `data`, `output` ani nazwy spoza kolumny `name`.

## Metryki (Alloy, exporter Postgresa, zapytanie własne)

- `pgboss_jobs{queue, state}` (gauge) i `pgboss_oldest_seconds{queue, state}` (gauge), plus etykiety `app`,
  `job="postgres"` (jak reszta metryk exportera Postgresa) zgodnie z `specs/3-ansible-agent-baseline/contracts/telemetry-labels.md`.
- Najwyżej 8 serii na kolejkę.

## Logi

- Worker, jeden wiersz JSON na zakończone zadanie:
  `{"level":"info|error","msg":"job","queue":"...","status":"completed|failed|retry","duration_ms":N}`.
- Realtime: `{"level":"info","msg":"realtime connect|disconnect"}` oraz co 60 s
  `{"level":"info","msg":"realtime stats","connections":N,"events_per_min":N}`.
- Bez danych zadań, identyfikatorów połączeń, IP i treści zdarzeń.

## Ślady

- Atrybut zasobu `app.role` = `next`, `worker` albo `realtime` (Alloy nadpisuje `service.name`).
- Spany pg-boss (wysłanie, przetworzenie) z propagacją kontekstu przez zadanie; spany socket.io z
  instrumentacji; emisja z workera niesie kontekst zadania.

## Dashboard

- Panele HTTP z Traefika pomijają `code="101"` i ścieżki `/socket.io` w access logu.
- Panele kolejek (metryki powyżej) i zadań/realtime (z logów), puste bez danych.
