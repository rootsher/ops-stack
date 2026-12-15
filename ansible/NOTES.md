# ansible/

Baseline na każdym VPS apki: Docker, Grafana Alloy, backup bazy i wpis serwera w lokalnym Coolify. Decyzje:
`specs/3-ansible-agent-baseline/` (plan, research, kontrakt etykiet) oraz `specs/4-postgres-backups/` (backup).

## Uruchomienie

```bash
cd ansible
export ANSIBLE_VAULT_PASSWORD_FILE=~/.config/ops-stack/vault-pass
uv run ansible-playbook baseline.yml -l demo   # jedna apka
uv run ansible-playbook baseline.yml           # wszystkie
```

Nowa apka, po `baseline.yml` (repo, DNS, Coolify, baza, webhook, pierwszy deploy; zawsze dokładnie jedna):

```bash
uv run ansible-playbook new-app.yml -l demo
```

- Hasło do `secrets.yml` (Ansible Vault) leży w `~/.config/ops-stack/vault-pass` (0600, poza repo). Klucz SSH
  `~/.ssh/id_ed25519_vps` jest bez hasła. Decyzja operatora: przebieg o nic nie pyta.
- Token Cloudflare (`ops-stack new-app DNS`) wygasa 2027-12-14; potrzebny tylko w `new-app.yml`.
- Token Coolify wygasa ok. 2027-01-13, token Grafany `apps-vps-alloy` ok. 2027-12-14. Po wygaśnięciu pierwszego
  nie działa tylko playbook; po wygaśnięciu drugiego VPS przestaje wysyłać logi i metryki.
- Grafana jest wspólna z monitoringiem PC (`job="secmon"`, folder `PC Security`). Apki mają osobny token,
  `job` równe `vps` i `node` oraz folder `Apps`. Nie mieszać.
- `-l <app>` wybiera apkę. Nazwy i adresy dają `terraform output -json apps` (przez `inventory.sh`).
  Bez `-l` przebieg obejmuje wszystkie apki.
- Po każdej zmianie w tym katalogu: `./tests/offline.sh`.

## Pliki

- `baseline.yml`: serwery, role `docker`, `alloy`, `backup`, `coolify_server` (w tej kolejności).
- `new-app.yml`, rola `new_app`: działa na PC, przez API i `gh`. Przez SSH tylko czyta, czy baseline zainstalował
  backup (`stat`, nic nie zmienia). Nazwy zasobów:
  `specs/9-app-template/data-model.md`. Wymagania wobec apki: `APP_CONTRACT.md` w katalogu głównym.
- `tests/new-app.sh` i `tests/fakes/`: testy `new-app.yml` na atrapach, uruchamiane przez `offline.sh` (ok. 3 min).
- `tests/app-backup.sh`: test `app-backup` na prawdziwym Postgresie 18. Wymaga roota i Dockera, więc uruchamiać na VPS-ie
  (opis w nagłówku). `offline.sh` go nie uruchamia.
- `roles/backup/`: WAL-G, `app-backup`, skrypty dla kontenera bazy (`files/`), timery systemd, klucz publiczny GPG
  (`files/backup-public.asc`). Kontrakt: `specs/4-postgres-backups/contracts/`.
- `group_vars/all.yml`: przypięte wersje Dockera i Alloy (bez sekretów).
- `../ops-stack.yml` (poza Gitem, wzór `ops-stack.example.yml`): ustawienia instalacji, czyli domena, właściciel na
  GitHubie, adresy Grafana Cloud. Oba playbooki ładują go przez `vars_files`. Testy używają `tests/ops-stack.test.yml`.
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
- `new-app.yml` niczego nie usuwa i wszystko sprawdza przed pierwszym zapisem. Nowe sprawdzenie dodawać w
  `preflight.yml`.
- Superuser `postgres`: hasło losuje Coolify i nikt go nie zna (token bez `read:sensitive`). Ansible go nie ustawia.
  Rola `app`: hasło losuje Ansible i zapisuje je w Coolify (`APP_DB_PASSWORD`, `DATABASE_URL`). Zmienia się tylko przed
  pierwszym startem bazy, bo skrypt roli działa wtedy jeden raz.
- Gdy `new-app.yml` zapisze nowy `DATABASE_URL` (nowa baza), wdraża aplikację ponownie: Coolify przekazuje zmienne
  kontenerowi tylko przy deployu.
- Bazę uruchamiać przez `POST /deploy`: `/databases/<uuid>/start` nie zapisuje `started_at` i polecenie nie
  wiedziałoby, że baza już działała.
- Nowa aplikacja w Coolify ma nowy sekret webhooka. Stary hook w GitHubie najpierw wyłączyć, inaczej każdy push
  byłby po cichu odrzucany.
- Atrapy opisują Coolify 4.7.10. Po aktualizacji Coolify sprawdzić je z nowym kodem źródłowym.
- Backup, pułapki:
  - `/opt/app-backup` jest `root:root 0700`. Kontener bazy widzi tylko `mount/`, jako `/opt/app-backup`. UID 999
    (Postgres w kontenerze) nie może należeć do żadnego użytkownika hosta: rola `alloy` przenosi `alloy` na uid
    `alloy_uid` (64990), bo pakiet bierze pierwszy wolny, zwykle 999. Ten sam uid pozwala czytać procesy kontenera.
  - Dane w B2 mogą pochodzić od napastnika. `app-backup restore*` nigdy nie łączy klucza prywatnego z Postgresem ani
    `pg_restore`, a odtworzona baza startuje z `--network none`. Nie zmieniać tego bez nowego przeglądu
    bezpieczeństwa; `tests/app-backup.sh`, sekcja 9b, sprawdza wrogi zrzut i wrogą konfigurację.
  - WAL-G przypięty do 3.0.9 (`group_vars/all.yml`, suma SHA-256). Od 3.0.10 kopia bazowa do B2 nie działa
    ([wal-g#2874](https://github.com/wal-g/wal-g/issues/2874)). Nie podbijać bez sprawdzenia.
  - Klucz B2 z VPS-a nigdy nie dostaje `deleteFiles` ani zmiany ustawień bucketa. `offline.sh` sprawdza, czy
    `terraform/modules/app-backup/main.tf` nie ma uprawnienia z `delete`.
  - Podmienia się pliki w `mount/`, nigdy katalogu: jest podpięty do działającej bazy. Zmiana `walg`, `archive-wal`
    albo `walg.env` nie wymaga restartu bazy, bo skrypty czytane są przy każdym wywołaniu. `init-app-role.sh`
    działa tylko przy pierwszym starcie bazy.
  - Zmiana obrazu bazy (`new_app_postgres_image`) wymaga sprawdzenia WAL-G z nowym obrazem i `tests/app-backup.sh`
    z `PG_IMAGE`.
  - Baza założona przed backupami nie da się przerobić: nie ma mountu, a `postgres_conf` i skrypt roli działają tylko
    przy pierwszym starcie. Preflight `new-app.yml` to odmawia.
  - Ansible nie zna hasła superusera. `app-backup promote` bierze je ze zmiennych kontenera żywej bazy.
  - Klucz B2 apki bierze `baseline.yml` z `terraform output -json backups`. Bez `terraform apply` przebieg się nie zacznie.
  - Harmonogram działa na VPS (timer systemd), nigdy w Coolify: backup nie może zależeć od `ops-stack`.
