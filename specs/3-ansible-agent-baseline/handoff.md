# Handoff: 3-ansible-agent-baseline, 2026-10-08

## What was done

- PR otwarty: <https://github.com/rootsher/ops-stack/pull/10> (`Refs #3`, `Refs #5`).
- Zadania T001-T011 gotowe: `ansible/` (playbook, role `docker`, `alloy`, `coolify_server`, testy
  offline), klucz operatora w `terraform/`, `grafana/app-dashboard.json`, dokumentacja.
- Testy offline przechodzą. Rola Coolify sprawdzona na atrapie API, dowód dostarczenia na
  prawdziwym Alloy 1.22.1 z lokalnymi atrapami.

- 2026-10-08, na żywo: `demo` odtworzony przez Terraform, pełny playbook przeszedł, drugi przebieg `changed=0`
  przy odpowiadającej apce, dane i dashboard w Grafanie (171 serii), restart VPS, przypadki błędów.

## Decisions made this session

- Backup w całości w #4; telemetria z #5 robiona razem z #3. Opisy issue na GitHubie zmienione.
- Metryki tylko serwera, logi kontenerów przez journald, żeby Alloy działał bez roota i bez dostępu
  do Dockera.
- Klucz SSH bez hasła i hasło Vault w pliku na PC: operator nie chce kroków ręcznych.
- Operator pozwolił robić z serwerem `demo` wszystko, także go odtworzyć.
- Dowód dostarczenia metryk wymaga dwóch liczników naraz; powód jest w `roles/alloy/vars/main.yml`.

## Gate state

`approvals.plan: approved`, `stage: handed-off`. Implementację ocenia operator w PR.

## What did not work or is blocked

- Nie sprawdzono restartu VPS przy wyłączonym Coolify (zatrzymanie Coolify wymaga `sudo`).
- Coolify Sentinel na VPS próbuje wysyłać dane na domowy adres IP, port 8000, i zawsze kończy się to błędem
  (panel słucha tylko na `127.0.0.1`). Coolify nie pozwala go wyłączyć, więc Alloy odrzuca jego logi.
- Token Coolify wygasa ok. 2027-01-13.

## Next step

Operator przegląda i merguje PR #10. Potem #4 (backupy).
