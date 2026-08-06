# Handoff: 2-coolify-cloudflare-tunnel, 2026-08-03

## What was done

- PR otwarty: <https://github.com/rootsher/ops-stack/pull/8> (`Refs #2`, issue zostaje otwarte).
- `coolify/` gotowe i uruchomione na maszynie `ops-stack`. Zadania T001-T012, T017, T018 zrobione.
- Na żywo sprawdzone: start, trwałość danych po `down`/`up`, porty tylko na `127.0.0.1`,
  odrzucanie webhooków bez podpisu i z błędnym podpisem, przyjęcie poprawnego.
- Docker i reguła zapory zapisane też w repo `pc-config` (`docker/`).

## Decisions made this session

- Zwykły Docker przez `sudo`, bez grupy `docker`. Podman nie jest oficjalnie wspierany.
- Przez tunel tylko ścieżka webhooka; panel wyłącznie lokalnie.
- Kontenerom zablokowano `10.77.0.1` regułą w strefie firewalld `docker`, bo omijały strefę
  `remote` i dosięgały sshd.
- `Refs #2` zamiast `Closes #2`, dopóki nie przejdzie test z domeną.

## Gate state

`approvals.plan: approved`, `stage: handed-off`. Implementację ocenia operator w PR.

## Update: VPS i domena

- VPS `demo` odtworzony przez Terraform z kluczem Coolify; Coolify podłączył go bez ręcznych
  kroków na serwerze. Zapora: 80/443 tylko z Cloudflare, SSH tylko z adresu maszyny `ops-stack`.
- `https://demo-app.example.com` odpowiada 200 przez proxy Cloudflare (tryb Full strict).
  Konwencja: `<nazwa>-app.example.com`.
- Tunel `ops-stack-webhooks` i rekord `hooks.example.com` istnieją, poświadczenia w
  `coolify/tunnel-credentials.json`. Rekordy DNS i tryb SSL ustawiono w panelu, nie w kodzie.

## What did not work or is blocked

- Tunel nie działa, dopóki operator nie włączy go w `.env` (sudo) i nie wykona `up -d`.
- T014, T016: potrzebne repo testowe, do którego można pushować, i działający tunel.
- T015: potrzebne zatrzymanie Coolify (sudo).
- Niepotwierdzone: czy reguła zapory na PC przetrwa restart.

## Next step

Włączyć tunel i utworzyć repo testowe dla webhooka (T014).
