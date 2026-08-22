# Handoff: 3-ansible-agent-baseline, 2026-08-03

## What was done

- PR otwarty: <https://github.com/rootsher/ops-stack/pull/10> (`Refs #3`, `Refs #5`).
- Zadania T001-T011 gotowe: `ansible/` (playbook, role `docker`, `alloy`, `coolify_server`, testy
  offline), klucz operatora w `terraform/`, `grafana/app-dashboard.json`, dokumentacja.
- Testy offline przechodzą. Rola Coolify sprawdzona na atrapie API, dowód dostarczenia na
  prawdziwym Alloy 1.22.1 z lokalnymi atrapami.

## Decisions made this session

- Backup w całości w #4; telemetria z #5 robiona razem z #3. Opisy issue na GitHubie zmienione.
- Metryki tylko serwera, logi kontenerów przez journald, żeby Alloy działał bez roota i bez dostępu
  do Dockera.
- Operator pozwolił robić z serwerem `demo` wszystko, także go odtworzyć.
- Dowód dostarczenia metryk wymaga dwóch liczników naraz; powód jest w `roles/alloy/vars/main.yml`.

## Gate state

`approvals.plan: approved`, `stage: handed-off`. Implementację ocenia operator w PR.

## What did not work or is blocked

- Nic nie było jeszcze uruchomione na prawdziwym VPS ani z prawdziwą Grafaną (T012-T015).
- T012 czeka na operatora: klucz SSH z hasłem oraz tokeny Coolify i Grafana Cloud.
- `grafana_cloud_prometheus_url` i `grafana_cloud_prometheus_user` w `ansible/group_vars/all.yml` są
  puste. Bez nich playbook zatrzyma się na sprawdzeniu wstępnym.

## Next step

Operator wykonuje sekcję 2 z `quickstart.md`. Potem odtworzenie `demo` i pierwszy przebieg
playbooka (sekcja 3). `Closes #3` i `Closes #5` dopisać do PR dopiero po sekcjach 3-6.
