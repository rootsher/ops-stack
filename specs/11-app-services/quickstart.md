# Quickstart: weryfikacja na `demo`

Wymagania: gałąź scalona lub sprawdzana lokalnie, `ansible/` jak w `ansible/NOTES.md`, `app-demo` z kodem
nowego szablonu.

1. **Zaślepka**: `uv run ansible-playbook baseline.yml -l demo`. Zatrzymać usługę `web` w panelu Coolify i
   `curl -si https://demo-app.<domain>/` -> `503`, `Retry-After: 15`, `Cache-Control: no-store`; start `web` ->
   `200`. Sprawdzić certyfikat (bez błędu 526 w Cloudflare).
2. **Przejście na compose**: push kodu szablonu do `app-demo`, `uv run ansible-playbook new-app.yml -l demo`
   (PATCH na compose, wdrożenie). `/api/ready` -> `200`. Drugie uruchomienie -> `changed=0`.
3. **Przerwa (SC-004, SC-008)**: w trakcie pustego commita do `app-demo` odpytywać adres co 0,5 s; tylko
   `200` i `503`, czas z `503` poniżej 60 s.
4. **Zadania (SC-002)**: zlecić zadanie zajmujące CPU; zmierzyć medianę czasu `GET /` (20 prób) z zadaniem i
   bez; różnica <= 20%.
5. **Cron (SC-003)**: `WORKER_MIN=WORKER_MAX=3`, przykładowy cron co minutę; po 30 min w Grafanie 30 wierszy
   `job` dla kolejki, bez duplikatów terminów.
6. **Monitoring (SC-005)**: zatrzymać `worker`, zlecić zadania; panel "oldest waiting" rośnie w ciągu 2 min.
7. **Realtime (SC-006)**: połączyć się z przeglądarki, 10 min bezczynności -> połączenie żyje; wdrożenie ->
   ponowne połączenie w 30 s; zlecone zadanie -> powiadomienie tylko w tej karcie.
8. **Serie (SC-007)**: liczba serii `demo` w Grafanie < 1000.
9. **Panele HTTP**: przy otwartych połączeniach WebSocket p99 i "najwolniejsze ścieżki" bez `/socket.io`.
10. **SC-001**: w `app-demo` dodać ścieżkę w `Caddyfile` i usługę; push; działa bez zmian w ops-stack.

Wyniki wpisać do tego pliku (data, wartości), jak w `specs/4-postgres-backups/quickstart.md`.

## Wyniki (2026-12-16, `demo`)

| Krok | Wynik |
|---|---|
| 1. Zaślepka | `baseline.yml -l demo`: OK (`changed=11`). Na VPS dla nieznanego hosta `503`, `Retry-After: 15`, `Cache-Control: no-store`, także dla POST. Przez Cloudflare w czasie wdrożenia `503` z zaślepki, bez błędu certyfikatu (R4 potwierdzone). |
| 2. Przejście na compose | `new-app.yml -l demo`: OK (`changed=4`), cztery usługi healthy. Zaślepka przez ok. 3 min 20 s (dwa wdrożenia przy przełączeniu). Drugi przebieg `changed=0`. |
| 3. Przerwa (SC-004, SC-008) | Pusty commit: ok. 25 s odpowiedzi `503` z zaślepki, zero `502` i `404`. Pojedyncze żądania (pojedyncze sztuki) przekraczały 3 s w trakcie budowania obrazu: build zajmuje CPU VPS-a. |
| 4. Zadania a strona (SC-002) | Nie mierzone z zadaniem zajmującym CPU w 100% (przykład w szablonie jest lekki). Do zrobienia przy pierwszej apce z ciężkim zadaniem. |
| 5. Cron (SC-003) | Na żywo: `example-cron` (co godzinę) wykonał się raz o 11:00. Jedno wykonanie na termin przy dwóch instancjach sprawdza test w CI szablonu (precyzja sekundowa). 30-minutowej próby z 3 procesami nie robiono. |
| 6. Monitoring (SC-005) | Worker zatrzymany, 3 zadania: `pgboss_jobs{queue="example",state="created"} 3`, `pgboss_oldest_seconds` 41 po 40 s (exporter w Alloy). Po starcie workera zadania wykonane. |
| 7. Realtime (SC-006) | Bezczynne połączenie przez 11 min bez rozłączenia. Połączenie WebSocket w ok. 0,4 s, zadanie -> worker -> `job:done` tylko w tej karcie; obcy `Origin` odrzucony. Znaleziony i poprawiony błąd: `@socket.io/postgres-emitter` 0.1.1 nie pasuje do adaptera 0.5.0 (brak `nsp`). |
| 8. Serie (SC-007) | 790 aktywnych serii (limit 1000; wcześniej ok. 470). |
| 9. Panele HTTP | Zapytania bez `code="101"` w dashboardzie; dashboard do ponownego importu ręcznie. |
| 10. SC-001 | Nie sprawdzane na żywo; wynika z układu (routing w `Caddyfile` repo apki, ops-stack zna tylko `web`). |

Uwaga: pierwszy przebieg `baseline.yml` loguje w Alloy błąd zapytania pg-boss, dopóki `db_monitor` (uruchamiany po `alloy`) nie utworzy funkcji; potem błędów nie ma.
