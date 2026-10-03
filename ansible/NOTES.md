# ansible/

Baseline na każdym VPS apki: Docker, Grafana Alloy i wpis serwera w lokalnym Coolify. Decyzje:
`specs/3-ansible-agent-baseline/` (plan, research, kontrakt etykiet). Agent backupowy wchodzi w #4.

## Uruchomienie

```bash
cd ansible
export ANSIBLE_VAULT_PASSWORD_FILE=~/.config/ops-stack/vault-pass
uv run ansible-playbook baseline.yml -l demo   # jedna apka
uv run ansible-playbook baseline.yml           # wszystkie
```

- Hasło do `secrets.yml` (Ansible Vault) leży w `~/.config/ops-stack/vault-pass` (0600, poza repo). Klucz SSH
  `~/.ssh/id_ed25519_vps` jest bez hasła. Decyzja operatora: przebieg o nic nie pyta.
- Token Coolify wygasa ok. 2027-01-13, token Grafany `apps-vps-alloy` ok. 2027-12-14. Po wygaśnięciu pierwszego
  nie działa tylko playbook; po wygaśnięciu drugiego VPS przestaje wysyłać logi i metryki.
- Grafana jest wspólna z monitoringiem PC (`job="secmon"`, folder `PC Security`). Apki mają osobny token,
  `job` równe `vps` i `node` oraz folder `Apps`. Nie mieszać.
- `-l <app>` wybiera apkę. Nazwy i adresy dają `terraform output -json apps` (przez `inventory.sh`).
  Bez `-l` przebieg obejmuje wszystkie apki.
- Po każdej zmianie w tym katalogu: `./tests/offline.sh`.

## Pliki

- `baseline.yml`: jedyny playbook, role `docker`, `alloy`, `coolify_server` (w tej kolejności).
- `group_vars/all.yml`: przypięte wersje Dockera i Alloy, adresy Grafana Cloud (bez sekretów).
- `roles/alloy/templates/config.alloy.j2`: konfiguracja Alloy. `roles/alloy/tasks/delivery.yml`: dowód dostarczenia.
- `secrets.yml`: zaszyfrowany Vault, poza Gitem; zmiany przez `ansible-vault edit`. Nie czytać i nie
  odszyfrowywać. Nazwy pól: `secrets.example.yml`.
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
- Logi trafiają do Grafany bez filtrowania. Uwaga na dane, których apka nie loguje celowo: błędy
  Postgresa z wartościami wierszy, adresy IP w logach proxy.
- Nie ustawiać `ANSIBLE_KEEP_REMOTE_FILES`: token Coolify zostałby w plikach tymczasowych.
- Apki bez `network_mode: host`: miałyby dostęp do panelu Alloy na `127.0.0.1:12345`.
- Dashboard `grafana/app-dashboard.json` importuje się ręcznie, raz. Działa na etykietach z
  `specs/3-ansible-agent-baseline/contracts/telemetry-labels.md`. Zmiana etykiety wymaga zmiany dashboardu.
- Coolify sam stawia na VPS kontener `coolify-sentinel` (wykresy w panelu) i nie ma na to wyłącznika;
  usunięty wraca. Nie może dosięgnąć lokalnego panelu, więc tylko loguje błędy. Alloy odrzuca jego logi.
- Backup (#4): nowa rola w tym samym playbooku. Harmonogram działa na VPS, nigdy w Coolify,
  bo backup zależałby wtedy od `ops-stack`.
