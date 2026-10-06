# Odtworzenie od zera

Pełna kolejność: od pustego PC do działającej apki. **Ręcznie** oznacza krok w panelu lub z `sudo`;
reszta to komendy z repo. Szczegóły i sprawdzenie każdego etapu są w podanych plikach `quickstart.md`.

## Co mieć w kopii zapasowej

Tych rzeczy nie ma w Git i skrypt ich nie odtworzy:

| Plik lub dane | Skutek utraty |
|---|---|
| `terraform/terraform.tfstate`, `terraform.tfvars` | Terraform nie zna istniejących serwerów i chce utworzyć nowe |
| `coolify/.env` (głównie `APP_KEY`) i wolumeny Dockera Coolify | Coolify traci klucze, hasła baz i powiązania z serwerami |
| `coolify/tunnel-credentials.json` | trzeba założyć tunel od nowa |
| `~/.config/ops-stack/vault-pass`, `ansible/secrets.yml` | trzeba wygenerować nowe tokeny |
| `~/.ssh/id_ed25519_vps` | Ansible nie zaloguje się na istniejące VPS-y |

Te pliki razem dają roota na wszystkich VPS-ach, więc kopia musi być zaszyfrowana, a jej hasło trzymane
osobno. Nigdy w Git ani na zwykłym dysku w chmurze.

Utrata tych plików nie zatrzymuje działających apek. Blokuje wdrożenia i zarządzanie.

**Uwaga:** gdy przepadną dane Coolify, nie uruchamiać `new-app.yml` dla istniejącej apki z danymi.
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
