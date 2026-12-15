# Odtworzenie od zera

Pełna kolejność: od pustego PC do działającej apki. **Ręcznie** oznacza krok w panelu lub z `sudo`;
reszta to komendy z repo. Szczegóły i sprawdzenie każdego etapu są w podanych plikach `quickstart.md`.

## Kopia zapasowa

`backup/ops-backup` codziennie wysyła do Backblaze B2 (bucket `<prefiks>-ops-stack`) zaszyfrowany zrzut bazy Coolify.
Nic więcej: kluczy w kopii nie ma. Bazy apek mają własne kopie na VPS-ach, zob. [Odtworzenie bazy apki](#odtworzenie-bazy-apki).
Stan Terraform (`terraform/`) leży w B2 i nie wymaga osobnej kopii, zob. krok 9 niżej.

**W KeePassXC trzymać:**

| Co | Skąd | Bez tego |
|---|---|---|
| hasło kopii | pokazuje `setup`, raz | kopii nie da się otworzyć |
| `APP_KEY` Coolify (razem z `base64:`) | `sudo grep ^APP_KEY= coolify/.env` | sekretów z odtworzonej bazy nie da się odczytać |
| klucz SSH do VPS-ów | załącznik `~/.ssh/id_ed25519_vps` | Ansible nie zaloguje się na istniejące VPS-y |
| klucz GPG prywatny `app-backup-private.asc` | załącznik, krok 10 niżej | żadnej kopii bazy apki nie da się otworzyć |
| login do Backblaze z kodami 2FA | konto B2 | brak dostępu do kopii |

Jeden klucz GPG jest dla wszystkich apek. Nic nie trzeba trzymać osobno dla każdej z nich.

Plik `.kdbx` musi mieć kopię poza tym komputerem. Resztę tworzy się po awarii na nowo, w panelach: klucz B2, tokeny
Hetznera, Cloudflare, Grafany i Coolify, hasło Vaulta oraz tunel.

| Polecenie | Co robi |
|---|---|
| `sudo backup/ops-backup setup` | łączy z B2 (pyta tylko za pierwszym razem), instaluje codzienny timer, robi kopię i próbne odtworzenie |
| `sudo backup/ops-backup restore` | nowy PC: odtwarza bazę z `APP_KEY` i uruchamia Coolify |
| `sudo ops-backup run` | kopia teraz, np. po dodaniu apki |
| `sudo ops-backup drill` | odtwarza ostatnią kopię do bazy tymczasowej i sprawdza, czy pasuje do niej `APP_KEY` wklejony z KeePassXC |
| `sudo ops-backup list` | lista kopii (14 dziennych, 12 miesięcznych) |

Przed `setup`, **ręcznie** w Backblaze: prywatny bucket tylko na tę kopię i klucz `Read and Write` ograniczony do tego
bucketa. Ten klucz nie może trafić na żaden VPS.

Dzień, w którym PC był wyłączony, nadrabia się po starcie. Gdy przez 3 dni nie uda się żadna kopia, idzie alert do
Grafany (`secmon`). Po zmianie skryptu w repo uruchomić `setup` ponownie: timer używa kopii w `/usr/local/sbin`.

Cofnięcie: `sudo systemctl disable --now ops-backup.timer`, usunąć `/etc/ops-backup`, `/var/lib/ops-backup`,
`/usr/local/sbin/ops-backup` i `/etc/systemd/system/ops-backup.*`.

## Nowy PC, gdy jest kopia

1. Zainstalować Dockera ([#2, krok 0](specs/2-coolify-cloudflare-tunnel/quickstart.md)), `terraform`, `uv`, `gh`, `jq`;
   `gh auth login`; sklonować repo.
2. Utworzyć w Backblaze nowy klucz do bucketa `<prefiks>-ops-stack`. Potem `sudo backup/ops-backup restore` i wkleić klucz,
   hasło kopii oraz `APP_KEY`.
3. Reguła firewalla dla kontenerów ([#2, krok 2.5](specs/2-coolify-cloudflare-tunnel/quickstart.md)).
4. Klucz SSH z KeePassXC zapisać jako `~/.ssh/id_ed25519_vps` (prawa `0600`).
5. Z kolejności niżej zrobić kroki 3 (tunel), 4 i 5 (tylko nowe tokeny), 6 (nowe hasło Vaulta i `secrets.yml`), 8 (nowy
   token Hetznera) oraz 9 (tylko klucze B2 i `terraform init`; bucket stanu już istnieje). Potem
   `terraform -chdir=terraform plan` powinien pokazać brak zmian. Istniejące serwery nie wymagają importu.
6. `baseline.yml` dla wszystkich apek, żeby VPS-y dostały nowy token Grafany.
7. Bazy apek: [Odtworzenie bazy apki](#odtworzenie-bazy-apki), tylko gdy apka ma dane.

Reszta tego pliku dotyczy zakładania wszystkiego od zera, bez kopii.

**Uwaga:** bez odtworzonej bazy Coolify nie uruchamiać `new-app.yml` dla istniejącej apki z danymi.
Utworzy nową, pustą bazę; stara zostanie na VPS, ale apka nie będzie z niej korzystać. Pusta baza to nie odtworzenie:
zob. [Odtworzenie bazy apki](#odtworzenie-bazy-apki).

## Kolejność

1. **Narzędzia**: `terraform`, `uv`, `gh`, `jq`, Docker przez `sudo`
   ([#2, krok 0](specs/2-coolify-cloudflare-tunnel/quickstart.md)). **Ręcznie:** `gh auth login`.
   **Ustawienia tej instalacji** (poza Gitem, bez sekretów): `cp ops-stack.example.yml ops-stack.yml` i wpisać domenę,
   właściciela repozytoriów na GitHubie oraz adresy Grafana Cloud (krok 5). Kopię trzymać obok `.kdbx`.
2. **Coolify** ([#2, krok 2](specs/2-coolify-cloudflare-tunnel/quickstart.md)): `coolify/init-env.sh`,
   start przez `sudo docker compose up -d`.
   **Ręcznie w panelu** `http://coolify.localhost:8000`:
   - konto administratora i 2FA w ciągu 10 minut od startu,
   - reguła firewalla blokująca kontenerom SSH tej maszyny (`sudo`, w tym samym kroku),
   - klucz ED25519 `coolify-app-servers` (Keys & Tokens -> Private Keys),
   - włączenie API i token z prawami `read`, `write`, `deploy`.
3. **Tunel webhooków** ([#2, krok 4](specs/2-coolify-cloudflare-tunnel/quickstart.md)).
   **Ręcznie:** `cloudflared tunnel login`, utworzenie tunelu i trasy `hooks.example.com`. Potem usunąć
   `~/.cloudflared/cert.pem` **oraz** token `Cloudflare Tunnel API Token...` w Cloudflare -> My Profile ->
   API Tokens. Logowanie tworzy go samo, ma szerokie prawa, a działający tunel go nie używa.
4. **Cloudflare, ręcznie:** SSL/TLS strefy `example.com` ustawić na "Full (strict)" i utworzyć token DNS
   (tabela niżej).
5. **Grafana Cloud, ręcznie:** token w `ansible/secrets.yml`, adresy i numery użytkowników w `ops-stack.yml`
   ([#3, krok 2](specs/3-ansible-agent-baseline/quickstart.md)), import `grafana/app-dashboard.json`.
6. **Sekrety Ansible** ([#3, krok 2](specs/3-ansible-agent-baseline/quickstart.md)): klucz
   `~/.ssh/id_ed25519_vps`, hasło Vaulta i `ansible/secrets.yml`. Nazwy pól: `ansible/secrets.example.yml`.
7. **GitHub, raz:** repo `app-template` oznaczone jako template i dostęp do wspólnego CI:
   ```bash
   gh api -X PATCH repos/<właściciel>/app-template -F is_template=true
   gh api -X PUT repos/<właściciel>/ops-stack/actions/permissions/access -f access_level=user
   ```
   Od tej chwili workflow każdego własnego repo może czytać zatwierdzone pliki `ops-stack`. Sekretów nie
   wolno więc tu zatwierdzać nawet w prywatnym repo.
8. **Hetzner, ręcznie:** projekt i token API (Read & Write), wpisany jako `hcloud_token`.
   `terraform/terraform.tfvars` według `terraform.tfvars.example`.
9. **Backblaze B2, raz** ([#4, krok 1](specs/4-postgres-backups/quickstart.md)):
   - **Ręcznie w panelu:** klucz `terraform-admin` (wszystkie buckety, `Read and Write`), wpisany jako `b2_key_id`
     i `b2_key` w `terraform/terraform.tfvars`. Ten klucz nigdy nie trafia na VPS.
   - Prefiks nazw bucketów (nazwy w B2 są globalne): `b2_bucket_prefix` w `terraform/terraform.tfvars`.
   - Kluczem `terraform-admin`, przez `uvx b2`: prywatny bucket `<prefiks>-terraform-state` i klucz `terraform-state`
     tylko do niego. Sekret trafia do `~/.config/ops-stack/b2-credentials` (0600), nie na ekran.
   - Nazwa tego bucketu w `terraform/backend.hcl` (wzór: `backend.hcl.example`, poza Gitem), potem
     `terraform -chdir=terraform init -backend-config=backend.hcl`.
   - Audyt kopii na GitHubie: sekrety repo `B2_AUDIT_KEY_ID` i `B2_AUDIT_KEY` z `terraform output -json backup_audit_key`
     oraz `B2_BUCKET_PREFIX` (sam prefiks). Wartości przekazywać do `gh secret set` przez stdin, nie na ekran.
10. **Para kluczy GPG do kopii apek, raz.** Generowana w RAM, bez hasła i bez daty wygaśnięcia. Nowa para przy istniejących
    kopiach oznacza, że stare otworzy tylko stary klucz. Uruchomić z korzenia repo:
    ```bash
    export GNUPGHOME=$(mktemp -d -p /dev/shm gnupg.XXXXXX)
    gpg --batch --passphrase '' --quick-gen-key 'ops-stack app backups' rsa4096 encr never
    gpg --armor --export > ansible/roles/backup/files/backup-public.asc
    (umask 077; gpg --batch --armor --export-secret-keys > /dev/shm/app-backup-private.asc)
    ```
    - **Ręcznie:** załącznik `/dev/shm/app-backup-private.asc` do KeePassXC jako `app-backup-private.asc`.
    - Potem usunąć kopie z RAM: `rm -rf "$GNUPGHOME" /dev/shm/app-backup-private.asc; unset GNUPGHOME`.
    - Publiczny `ansible/roles/backup/files/backup-public.asc` commitować. Prywatny nigdy do repo.
11. **Każda apka.** `apply` tworzy bucket `<prefiks>-app-<nazwa>` i klucz dla VPS-a. `baseline.yml` musi być przed `new-app.yml`:
   ```bash
   # dopisać apkę w terraform/terraform.tfvars
   terraform -chdir=terraform apply
   cd ansible && export ANSIBLE_VAULT_PASSWORD_FILE=~/.config/ops-stack/vault-pass
   uv run ansible-playbook baseline.yml -l <nazwa>
   uv run ansible-playbook new-app.yml -l <nazwa>
   ```

   Przerwany przebieg można po prostu powtórzyć. Gdy został zabity w trakcie, usunąć klucz z pamięci:
   `rm -rf /dev/shm/new-app-*`.

## Usunięcie lub odtworzenie VPS

Rekord DNS wskazujący na oddany adres IP pozwala jego następnemu właścicielowi serwować treść pod naszą
domeną. Dlatego rekord idzie pierwszy:

- **Usunięcie apki:** 1) rekord `<nazwa>-app` w Cloudflare, 2) webhook i klucz deploy w repo, 3) projekt
  `app-<nazwa>`, klucz i serwer w Coolify, 4) `terraform state rm 'module.backup["<nazwa>"].b2_bucket.this'`
  (bucket ma `prevent_destroy`, a kopie mają zostać), 5) wpis w `terraform.tfvars` i `terraform apply`. Kopie bazy
  zostają w B2, bucket zarządza się odtąd ręcznie.
- **Odtworzenie serwera** (`terraform apply -replace`): usunąć rekord przed `apply`, potem `baseline.yml` i
  `new-app.yml`, które utworzy go z nowym adresem. Dane bazy wracają z B2, zob. [Odtworzenie bazy apki](#odtworzenie-bazy-apki).

## Odtworzenie bazy apki

Kopie: odtworzenie do dowolnej chwili z ostatnich 14 dni (PITR) i pełne zrzuty raz w tygodniu, przez 12 miesięcy (LTR).
Kopiowana jest baza, nie pliki w kontenerze apki. Polecenia `app-backup` i ich zasady: [kontrakt](specs/4-postgres-backups/contracts/app-backup-cli.md).

Każde odtworzenie wymaga klucza prywatnego z KeePassXC. Plik na PC istnieje tylko w `/dev/shm` i jest usuwany po użyciu:

```bash
# KeePassXC: załącznik app-backup-private.asc -> /dev/shm/app-backup-private.asc
ssh -i ~/.ssh/id_ed25519_vps root@<ip> app-backup restore '2026-10-08 09:30:00' < /dev/shm/app-backup-private.asc
rm -f /dev/shm/app-backup-private.asc
```

- Czas w UTC, `RRRR-MM-DD GG:MM:SS`, albo z jawną strefą, np. `'2026-10-08 10:30:00+01'`.
- `restore` używa kopii bazowej sprzed tej chwili. Sięga do ok. 14 dni wstecz. Starsze dane: zrzut (`restore-dump`).
- `restore` i `restore-dump` tylko przygotowują bazę obok żywej. Żywa działa dalej, aż do `promote`.
- Zawsze w tej kolejności: sprawdzić dane w odtworzonej bazie jako `app`, nie superuser
  (`docker exec -it app-backup-restore psql -U app app`; funkcje i widoki w bazie należą do apki),
  potem `app-backup promote` (podmiana) albo `app-backup discard` (wyrzucenie). `promote` nie potrzebuje klucza.

### Pomyłka w danych

1. Ustalić czas tuż przed błędem (UTC).
2. `restore '<czas>'` z kluczem, jak wyżej.
3. Sprawdzić dane. Jeśli są złe, `discard`.
4. `promote`. Żywa baza zatrzymuje się na czas podmiany. Późniejsze zmiany zostają w wolumenie
   `app-backup-before-<czas>`, nie są usuwane. `DATABASE_URL` pozostaje ważny.
5. Wolumen usunąć ręcznie (`docker volume rm`), gdy nie jest potrzebny. Nic go nie usuwa automatycznie.

### Stary stan (zrzut tygodniowy)

1. `ssh ... root@<ip> app-backup list`: pod `cluster <id>` są kopie bazowe i zrzuty. Zrzut to wiersz `dump <nazwa>`.
2. `restore-dump <nazwa> < klucz`, z nazwą bez prefiksu `dump `. Baza powstaje obok żywej.
3. Sprawdzić, potem `promote` albo `discard`. Zrzut ma dane z chwili zrzutu, nie z dowolnej chwili.

### Utracony VPS

1. Stary rekord DNS usunąć, jak w [usunięciu lub odtworzeniu VPS](#usunięcie-lub-odtworzenie-vps).
   Odtworzyć serwer: `terraform -chdir=terraform apply -replace='module.app["<nazwa>"].hcloud_server.this'`.
   Jeśli serwer już nie istnieje, wystarczy `apply` bez `-replace`. Plan przed `apply` pokazać operatorowi.
2. Gdy adres IP się powtórzył: `ssh-keygen -R <ip>`.
3. `baseline.yml -l <nazwa>`. Zainstaluje backup z tym samym kluczem B2 (zapisanym w stanie Terraform).
4. `new-app.yml -l <nazwa>`. Co zrobi, zależy od Coolify:
   - Wpis bazy w Coolify istnieje: baza startuje z istniejącymi hasłami. `DATABASE_URL` zostaje ważny. Baza jest pusta.
   - Wpisu bazy nie ma: powstaje nowa pusta baza z nowymi hasłami, a `DATABASE_URL` zapisywany jest od nowa.
   - `new-app.yml` odmawia i nic nie zmienia, gdy: `DATABASE_URL` istnieje, a bazy w Coolify nie ma (usunąć `DATABASE_URL`
     w panelu i uruchomić ponownie); baza była już uruchomiona bez podpięcia `/opt/app-backup` (baza sprzed backupów);
     na VPS-ie brakuje backupu albo nie ma SSH (najpierw `baseline.yml`). Sprawdzenia są w `ansible/roles/new_app/tasks/preflight.yml`.
5. Znaleźć identyfikator klastra sprzed awarii: `ssh ... root@<ip> app-backup list`. Nowa pusta baza ma własny, nowszy identyfikator.
6. `restore latest --from <id> < klucz` (wszystko, co zdążyło trafić do B2) albo `restore '<czas>' --from <id>`,
   sprawdzić dane, `promote`. Apka mogła już coś zapisać w pustej bazie.
   `promote` to zastąpi, stare dane zostają w wolumenie `app-backup-before-<czas>`.

### Przejęty VPS

Sygnał z zewnątrz: workflow `backup-audit` (GitHub Actions, co 6 godzin) kończy się błędem i GitHub wysyła maila, gdy
plik w buckecie został ukryty wcześniej, niż robią to reguły, nadpisany inną treścią, albo gdy kopie przestały powstawać.

Klucz B2 z VPS-a może tylko listować, czytać i zapisywać pliki w buckecie apki. Nie może trwale usunąć kopii.
Może za to ukryć albo nadpisać plik, a także **dopisać fałszywą kopię** (klucz publiczny jest na VPS-ie). Ukryte pliki
B2 usuwa po 14 dniach, więc **masz 14 dni na przywrócenie**. Kolejność ma znaczenie:

1. Ustalić najwcześniejszą możliwą chwilę przejęcia (T0, UTC). Wszystko, co w buckecie powstało później, jest niepewne.
2. Wymienić klucz VPS-a. Stary klucz zostanie usunięty w ramach tego `apply`, więc atakujący traci dostęp do B2:
   ```bash
   terraform -chdir=terraform apply -replace='module.backup["<nazwa>"].b2_application_key.vps'
   ```
   Plan powinien pokazać tylko to jedno `replace`.
3. Przywrócić pliki w buckecie `<prefiks>-app-<nazwa>` kluczem `terraform-admin` (panel B2, "Browse Files" z
   pokazywaniem wszystkich wersji). Ukryty plik: usunąć jego znacznik ukrycia. Nadpisany: usunąć najnowszą wersję,
   wtedy poprzednia znów jest bieżąca. Dotyczy wersji powstałych po T0. Sprawdzone 2026-12-13, zob.
   [quickstart, krok 6](specs/4-postgres-backups/quickstart.md).
4. Odtworzyć serwer, jak w [utraconym VPS](#utracony-vps) (`baseline.yml` da mu nowy klucz). **Nie odtwarzać bazy na
   przejętym serwerze**: klucz prywatny byłby w jego pamięci.
5. Odtworzyć bazę do chwili **sprzed T0** (`restore '<czas przed T0>'`) albo ze zrzutu sprzed T0. `app-backup` nie daje
   kluczowi prywatnemu spotkać się z odtwarzanymi danymi, a odtworzona baza startuje bez sieci, ale dane wybrane po T0
   mogą być podrzucone. `promote` bierze konfigurację serwera z żywej bazy, nie z kopii.
6. Klucz GPG nie leży na VPS-ie, więc przejęty serwer nie odczyta starych kopii. Jeśli klucz prywatny trafił kiedyś
   na przejęty serwer, kopie wszystkich apek nie są już poufne (jedna para kluczy). Wymiana pary wymaga osobnej decyzji.

## Tokeny

| Token | Uprawnienia | Gdzie leży | Wygasa | Po wygaśnięciu |
|---|---|---|---|---|
| Coolify API | `read`, `write`, `deploy` | `ansible/secrets.yml` | ok. 2027-01-13 | nie działają playbooki |
| Cloudflare `ops-stack new-app DNS` | `Zone > DNS > Edit`, tylko `example.com` | `ansible/secrets.yml` | 2027-12-14 | nie działa `new-app.yml` |
| Grafana `apps-vps-alloy` | `metrics:write`, `logs:write` | `ansible/secrets.yml` i VPS-y | ok. 2027-12-14 | VPS-y przestają wysyłać logi i metryki |
| Hetzner API | Read & Write | `terraform/terraform.tfvars` | według panelu | nie działa Terraform |
| B2 `terraform-admin` | wszystkie buckety, `Read and Write` | `terraform/terraform.tfvars` | bez terminu | nie działa Terraform; nigdy na VPS |
| B2 `terraform-state` | tylko `example-terraform-state`: listowanie, odczyt, zapis (bez kasowania) | `~/.config/ops-stack/b2-credentials` | bez terminu | nie działa `terraform` ani `inventory.sh` |
| B2 `backup-audit` | wszystkie buckety: tylko listowanie nazw i wersji | sekrety repo `B2_AUDIT_KEY_ID`, `B2_AUDIT_KEY` (z `terraform output backup_audit_key`) | bez terminu | audyt kopii (`backup-audit.yml`) kończy się błędem |
| B2 `app-<nazwa>-vps` | tylko `<prefiks>-app-<nazwa>`: listowanie, odczyt, zapis (bez kasowania) | stan Terraform, `/opt/app-backup/mount/walg.env` na VPS | bez terminu | backup tej apki zgłasza `reason=storage` |
| GitHub `gh` | logowanie operatora | keyring | nie dotyczy | nie działa `new-app.yml` |

Wymiana: utworzyć nowy token, `uv run ansible-vault edit secrets.yml`, usunąć stary w panelu. Po wymianie
tokenu Grafany uruchomić `baseline.yml` dla wszystkich apek. Klucz B2 VPS-a wymienia się jak w [przejętym VPS](#przejęty-vps).
