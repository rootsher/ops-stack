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
