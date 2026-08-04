# coolify/

Lokalny Coolify (orkiestrator deployów) i tunel Cloudflare na webhooki GitHuba. Pełny kontekst:
`specs/2-coolify-cloudflare-tunnel/` (plan, research, kontrakt endpointu). Uruchomienie i
weryfikacja krok po kroku: `quickstart.md` w tym folderze spec.

## Pliki

- `compose.yaml`: Coolify + Postgres + Redis. `compose.tunnel.yaml`: `cloudflared`, włączany przez
  `COMPOSE_FILE` w `.env` dopiero, gdy istnieje domena i tunel.
- `cloudflared.yml`: trasy tunelu. Jedna dokładna ścieżka webhooka, reszta 404.
- `init-env.sh`: jednorazowo generuje `.env`. `host/daemon.json`: ustawienia Dockera na hoście.
- `tests/config.sh`: offline, uruchamiać po każdej zmianie w tym katalogu.
  `tests/webhook-signature.sh`: na działającym Coolify; poprawny podpis wyzwala prawdziwy deploy.

## Zasady i pułapki

- `.env` należy do roota: `APP_KEY` i hasło bazy wystarczą, by odczytać klucze SSH do VPS-ów.
  Nie czytać go i nie zmieniać właściciela z powrotem.
- Docker tylko przez `sudo`. Nie dodawać użytkownika do grupy `docker` (to root bez hasła).
- Każdy port musi mieć prefiks `127.0.0.1:`. Porty Dockera omijają zwykłe reguły firewalld.
- Kontenery wchodzą na hosta strefą firewalld `docker` (ACCEPT), z pominięciem strefy `remote`.
  Reguła `drop` dla `10.77.0.1` w strefie `docker` chroni sshd; nie usuwać.
- Nie montować gniazda Dockera i nie uruchamiać oficjalnego instalatora Coolify: działa jako
  root, zmienia `daemon.json` i dopisuje klucz SSH do roota. Serwer `localhost` w panelu jest
  celowo nieosiągalny, bo apki wdrażamy wyłącznie na VPS-y.
- `docker compose down -v` usuwa bazę i klucze SSH. Utrata `APP_KEY` z `.env` czyni sekrety w
  bazie nieczytelnymi.
- Nowa ścieżka w `cloudflared.yml` wystawia kolejny fragment Coolify do internetu. Panel, który
  ma klucze SSH roota do VPS-ów, nie może wyjść przez tunel.
- Systemowa usługa `cloudflared.service` (tunel `pc`, zdalny SSH) to osobny tunel. Nie ruszać.
- "Ping" z GitHuba jest zielony nawet przy złym sekrecie. Dowodem jest dopiero push.
- Obrazy są przypięte digestem, a `AUTOUPDATE=false`. Aktualizacja = zmiana tagu i digestu w
  repo, po sprawdzeniu `docker-compose.prod.yml` w nowym tagu Coolify.
