# Handoff: 2-coolify-cloudflare-tunnel, 2026-08-03

## What was done

- Spec, plan (zatwierdzony) i `tasks.md`.
- Katalog `coolify/`: pliki compose, trasy tunelu, generator `.env`, `daemon.json`, testy.
  Zadania T001-T005, T008-T010, T012, T017, T018 zrobione.
- `coolify/tests/config.sh` przechodzi. `tests/webhook-signature.sh` sprawdzony tylko na atrapie
  serwera, nie na prawdziwym Coolify.
- Przegląd kodu i bezpieczeństwa wykonany przed pierwszym uruchomieniem; poprawki w commicie
  `fix(coolify): address review findings before first start`.

## Decisions made this session

- Zwykły Docker przez `sudo`, bez grupy `docker` (wybór operatora; Podman nie jest wspierany
  przez Coolify).
- Przez tunel tylko ścieżka webhooka; panel wyłącznie lokalnie.
- Aplikacje tylko na VPS z Terraform. Domena jeszcze nie istnieje, jest parametrem.
- `.env` należy do roota, bo `APP_KEY` i hasło bazy dają dostęp do kluczy SSH do VPS-ów.
- PR używa `Refs #2`, dopóki nie przejdzie test end-to-end.

## Gate state

`approvals.plan: approved`, `stage: implementing`.

## What did not work or is blocked

- Docker nie jest zainstalowany (sudo, operator), więc nic nie było uruchomione na żywo. Pliki
  compose nie przeszły jeszcze nawet `docker compose config`.
- T013, T015: potrzebny VPS. Polecenia `terraform` nie ma teraz w systemie.
- T014, T016: potrzebna domena w Cloudflare.
- Niesprawdzone: czy kontenery dosięgają sshd na `10.77.0.1:22` z pominięciem strefy `remote`.

## Next step

Operator wykonuje `quickstart.md` sekcja 0 (instalacja Dockera), T006.
