# Odtworzenie od zera

Pełna kolejność: od pustego PC do działającej apki. **Ręcznie** oznacza krok w panelu lub z `sudo`;
reszta to komendy z repo. Szczegóły i sprawdzenie każdego etapu są w podanych plikach `quickstart.md`.

## Kopia zapasowa

`backup/ops-backup` codziennie wysyła do Backblaze B2 (bucket `example-ops-stack`) zaszyfrowany zrzut bazy Coolify.
Nic więcej: kluczy w kopii nie ma, a bazy apek dostaną osobne backupy na VPS-ach (#4).

**W KeePassXC trzymać:**

| Co | Skąd | Bez tego |
|---|---|---|
| hasło kopii | pokazuje `setup`, raz | kopii nie da się otworzyć |
| `APP_KEY` Coolify (razem z `base64:`) | `sudo grep ^APP_KEY= coolify/.env` | sekretów z odtworzonej bazy nie da się odczytać |
| klucz SSH do VPS-ów | załącznik `~/.ssh/id_ed25519_vps` | Ansible nie zaloguje się na istniejące VPS-y |
| login do Backblaze z kodami 2FA | konto B2 | brak dostępu do kopii |

Plik `.kdbx` musi mieć kopię poza tym komputerem. Resztę tworzy się po awarii na nowo, w panelach: klucz B2, tokeny
Hetznera, Cloudflare, Grafany i Coolify, hasło Vaulta oraz tunel.

**Do czasu #4** stan Terraform (`terraform/terraform.tfstate`) jest tylko na tym PC i nie ma kopii. W #4 trafi do B2.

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
2. Utworzyć w Backblaze nowy klucz do bucketa `example-ops-stack`. Potem `sudo backup/ops-backup restore` i wkleić klucz,
   hasło kopii oraz `APP_KEY`.
3. Reguła firewalla dla kontenerów ([#2, krok 2.5](specs/2-coolify-cloudflare-tunnel/quickstart.md)).
4. Klucz SSH z KeePassXC zapisać jako `~/.ssh/id_ed25519_vps` (prawa `0600`).
5. Z kolejności niżej zrobić kroki 3 (tunel), 4 i 5 (tylko nowe tokeny), 6 (nowe hasło Vaulta i `secrets.yml`) oraz 8 (nowy
   token Hetznera). Istniejące serwery bez stanu Terraform trzeba zaimportować (`terraform import`).
6. `baseline.yml` dla wszystkich apek, żeby VPS-y dostały nowy token Grafany.

Reszta tego pliku dotyczy zakładania wszystkiego od zera, bez kopii.

**Uwaga:** bez odtworzonej bazy Coolify nie uruchamiać `new-app.yml` dla istniejącej apki z danymi.
Utworzy nową, pustą bazę; stara zostanie na VPS, ale apka nie będzie z niej korzystać.

## Kolejność

1. **Narzędzia**: `terraform`, `uv`, `gh`, `jq`, Docker przez `sudo`
   ([#2, krok 0](specs/2-coolify-cloudflare-tunnel/quickstart.md)). **Ręcznie:** `gh auth login`.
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
5. **Grafana Cloud, ręcznie:** token i adresy w `ansible/group_vars/all.yml`
   ([#3, krok 2](specs/3-ansible-agent-baseline/quickstart.md)), import `grafana/app-dashboard.json`.
6. **Sekrety Ansible** ([#3, krok 2](specs/3-ansible-agent-baseline/quickstart.md)): klucz
   `~/.ssh/id_ed25519_vps`, hasło Vaulta i `ansible/secrets.yml`. Nazwy pól: `ansible/secrets.example.yml`.
7. **GitHub, raz:** repo `app-template` oznaczone jako template i dostęp do wspólnego CI:
   ```bash
   gh api -X PATCH repos/rootsher/app-template -F is_template=true
   gh api -X PUT repos/rootsher/ops-stack/actions/permissions/access -f access_level=user
   ```
   Od tej chwili workflow każdego własnego repo może czytać zatwierdzone pliki `ops-stack`. Sekretów nie
   wolno więc tu zatwierdzać nawet w prywatnym repo.
8. **Hetzner, ręcznie:** projekt i token API (Read & Write), wpisany jako `hcloud_token`.
   `terraform/terraform.tfvars` według `terraform.tfvars.example`.
9. **Każda apka:**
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
  `app-<nazwa>`, klucz i serwer w Coolify, 4) wpis w `terraform.tfvars` i `terraform apply`.
- **Odtworzenie serwera** (`terraform apply -replace`): usunąć rekord przed `apply`, potem `baseline.yml` i
  `new-app.yml`, które utworzy go z nowym adresem. Dane z bazy przepadają razem z serwerem.

## Tokeny

| Token | Uprawnienia | Gdzie leży | Wygasa | Po wygaśnięciu |
|---|---|---|---|---|
| Coolify API | `read`, `write`, `deploy` | `ansible/secrets.yml` | ok. 2027-01-13 | nie działają playbooki |
| Cloudflare `ops-stack new-app DNS` | `Zone > DNS > Edit`, tylko `example.com` | `ansible/secrets.yml` | 2027-12-14 | nie działa `new-app.yml` |
| Grafana `apps-vps-alloy` | `metrics:write`, `logs:write` | `ansible/secrets.yml` i VPS-y | ok. 2027-12-14 | VPS-y przestają wysyłać logi i metryki |
| Hetzner API | Read & Write | `terraform/terraform.tfvars` | według panelu | nie działa Terraform |
| GitHub `gh` | logowanie operatora | keyring | nie dotyczy | nie działa `new-app.yml` |

Wymiana: utworzyć nowy token, `uv run ansible-vault edit secrets.yml`, usunąć stary w panelu. Po wymianie
tokenu Grafany uruchomić `baseline.yml` dla wszystkich apek.
