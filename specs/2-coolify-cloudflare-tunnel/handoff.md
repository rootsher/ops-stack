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

## What did not work or is blocked

- T013, T015: potrzebny VPS z Terraform (token Hetznera, zgoda na koszt). Polecenia `terraform`
  nie ma w systemie. Do tego czasu nie było żadnego prawdziwego deployu.
- T014, T016: potrzebna domena w Cloudflare. Kontener `cloudflared` nie był uruchamiany.
- Niepotwierdzone: czy reguła zapory przetrwa restart PC.
- W Coolify został projekt testowy `webhook-test` przypisany do nieosiągalnego `localhost`.
  Przy T013 utworzyć aplikację na VPS z nowym sekretem, a ten projekt usunąć.

## Next step

Operator przegląda i scala PR #8.
