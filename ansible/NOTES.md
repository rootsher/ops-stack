# ansible/

Baseline na każdym VPS apki: Docker, Grafana Alloy i wpis serwera w lokalnym Coolify. Decyzje:
`specs/3-ansible-agent-baseline/` (plan, research, kontrakt etykiet). Agent backupowy wchodzi w #4.

## Uruchomienie

```bash
cd ansible
uv run ansible-playbook baseline.yml -J -l demo   # jedna apka
uv run ansible-playbook baseline.yml -J           # wszystkie
```

- `-J` pyta o hasło do `secrets.yml` (Ansible Vault).
- `-l <app>` wybiera apkę. Nazwy i adresy dają `terraform output -json apps` (przez `inventory.sh`).
  Bez `-l` przebieg obejmuje wszystkie apki.
- Po każdej zmianie w tym katalogu: `./tests/offline.sh`.

## Pliki

- `baseline.yml`: jedyny playbook, role `docker`, `alloy`, `coolify_server` (w tej kolejności).
- `group_vars/all.yml`: przypięte wersje Dockera i Alloy, adresy Grafana Cloud (bez sekretów).
- `roles/alloy/templates/config.alloy.j2`: konfiguracja Alloy. `roles/alloy/tasks/delivery.yml`: dowód dostarczenia.
- `secrets.yml`: zaszyfrowany Vault, poza Gitem. Nie czytać i nie odszyfrowywać. Wzór: `secrets.example.yml`.
- `pyproject.toml` i `uv.lock`: przypięte `ansible-core` i `ansible-lint`.

## Zasady i pułapki

- Nazwa apki = nazwa hosta = etykieta `app` = nazwa serwera w Coolify. Zmiana nazwy to nowy serwer
  w Coolify i nowa etykieta w Grafanie.
- Coolify nie ma agenta na VPS. Łączy się kluczem SSH `coolify-app-servers` przez wpis serwera.
  Rola wyszukuje wpis po nazwie, poprawia adres i klucz hosta, a duplikatu nie tworzy.
- Odtworzony VPS pod tym samym IP ma nowy klucz hosta. Najpierw `ssh-keygen -R <ip>`, potem przebieg.
  Nie wyłączać weryfikacji klucza hosta; rola sama ustawi go w Coolify.
- Logi idą przez sterownik `journald` (`daemon.json`), a Alloy czyta tylko dziennik. Alloy nie dostaje
  grupy `docker` ani roota, bo gniazdo Dockera to root.
- Nazwa kontenera zmienia się przy każdym deployu, więc trafia do metadanych wpisu. Jako etykieta
  dałaby nieskończoną liczbę strumieni.
- Zmiana `daemon.json` restartuje Dockera. Tylko `live-restore: true` utrzymuje kontenery apki przy
  tym restarcie. Nie usuwać go.
- Metryki tylko serwera (`node`), bez osobnych metryk kontenerów: jedna apka na VPS, limit 1000 serii.
- Wersje Dockera i Alloy zmienia się w `group_vars/all.yml`, potem przebieg. Nic nie aktualizuje się samo.
- Preflight kończy przebieg dla wszystkich hostów (`any_errors_fatal`), zanim coś zmieni się na VPS.
  Nieznana nazwa apki i brak Coolify kończą się przed zmianami.
- Rola `alloy` kończy się dowodem dostarczenia: czeka na przyjęte próbki w lokalnym `/metrics` Alloy.
  Zły token zatrzymuje przebieg zamiast po cichu gubić dane.
- Dashboard `grafana/app-dashboard.json` importuje się ręcznie, raz. Działa na etykietach z
  `specs/3-ansible-agent-baseline/contracts/telemetry-labels.md`. Zmiana etykiety wymaga zmiany dashboardu.
- Backup (#4): nowa rola w tym samym playbooku. Harmonogram działa na VPS, nigdy w Coolify,
  bo backup zależałby wtedy od `ops-stack`.
