# Kontrakt: usługi apki

Zastępuje w `APP_CONTRACT.md` wiersze "Build", "Port", "Start" i sekcję o wdrożeniach bez przestoju.

## Wymagane

- `docker-compose.yml` w katalogu głównym repo.
- Usługa `web`: HTTP na `0.0.0.0:3000`, `GET /api/health` i `GET /api/ready` jak dziś, `healthcheck` w pliku,
  `wget` lub `curl` w obrazie, proces nie jako root, obsługa SIGTERM.
- Pozostałe usługi: bez `ports`, bez domen, bez `network_mode: host`, bez `scale`/`deploy.replicas` > 1
  (Coolify odrzuca wdrożenie), nie jako root.
- Obrazy budowane z repo bez sekretów i bez bazy, w pamięci VPS (4 GB razem z działającą apką).
- Migracje uruchamia jedna usługa; błąd migracji kończy ją kodem różnym od zera.
- Każda usługa łączy się z bazą małą pulą (domyślnie najwyżej 5 połączeń na proces).

## Co daje platforma

- Wszystkie zmienne apki z Coolify w każdej usłudze (`DATABASE_URL` także tam, gdzie niepotrzebny).
- Sieć z bazą dla każdej usługi.
- Domena `https://<nazwa>-app.<domain>` -> `web:3000`.
- Zaślepka 503 pod adresem apki, gdy `web` nie działa.
- Logi każdej usługi w Grafanie z etykietą `app`; traces przez `OTEL_EXPORTER_OTLP_ENDPOINT`.
- Statystyki kolejek, jeśli apka używa pg-boss w schemacie `pgboss`.

## Konsekwencje

- Każde wdrożenie ma przerwę (stare kontenery stop, nowe start); w tym czasie zaślepka.
- Stara i nowa wersja nie działają równolegle.
- Zadania cykliczne: przez bazę (pg-boss), nigdy przez Scheduled Tasks Coolify.
