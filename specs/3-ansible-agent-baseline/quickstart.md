# Quickstart: wspólny zestaw agentów na VPS apki

Polecenia bez innej wskazówki uruchamia się w `ansible/`.

## 1. Offline

`./tests/offline.sh` kończy się sukcesem.

## 2. Przygotowanie (raz)

1. Klucz SSH bez hasła: `ssh-keygen -t ed25519 -N '' -f ~/.ssh/id_ed25519_vps`. Część publiczną wpisać w `terraform/terraform.tfvars` jako
   `operator_ssh_public_key`.
2. Coolify (`http://coolify.localhost:8000`): włączyć API w ustawieniach i utworzyć token z prawami
   `read`, `write`, `deploy` (bez `root` i `read:sensitive`).
3. Grafana Cloud: utworzyć osobny token (nie ten z PC) z prawami `metrics:write` i `logs:write`. Adresy i identyfikatory
   Loki oraz Prometheus wpisać w `group_vars/all.yml`.
4. Hasło Vault wylosować do `~/.config/ops-stack/vault-pass` (0600) i ustawić
   `ANSIBLE_VAULT_PASSWORD_FILE` na ten plik. Potem `uv run ansible-vault create secrets.yml` i wpisać oba tokeny (nazwy w `secrets.example.yml`).
   Plik od razu powstaje zaszyfrowany; późniejsze zmiany przez `ansible-vault edit`.

## 3. Świeży VPS

**Usuwa serwer `demo` razem z danymi.** Najpierw sprawdzić, że nie ma tam nic do zachowania.

1. W `terraform/`: `terraform apply -replace='module.app["demo"].hcloud_server.this'`. Plan ma
   zastępować tylko serwer `demo` i dodawać klucz operatora.
2. Gdy adres się zmienił, poprawić rekord A `demo-app` w Cloudflare. Gdy adres jest ten sam, wykonać
   `ssh-keygen -R <ip>`.
3. `time uv run ansible-playbook baseline.yml -l demo`: bez błędów, poniżej 15 minut.
4. W Coolify jest jeden serwer `demo`, osiągalny, z działającym proxy.
5. Wdrożyć `app-demo`; `https://demo-app.example.com` odpowiada 200.
6. Na VPS `ss -ltn`: Alloy słucha tylko na `127.0.0.1`. Z zewnątrz nie ma nowych portów.

## 4. Grafana

1. Zaimportować `grafana/app-dashboard.json` do folderu `Apps`.
2. Na liście `app` jest `demo`; widać świeże metryki i logi, także logi kontenera apki.
3. `count({app="demo"})` zwraca mniej niż 1000.

## 5. Powtórny przebieg i restart

1. Odpytywać `https://demo-app.example.com` co sekundę i uruchomić playbook ponownie: `changed=0`,
   wszystkie odpowiedzi poprawne.
2. Zatrzymać Coolify, zrestartować VPS: w ciągu 2 minut dane znów docierają do Grafany, a apka
   odpowiada. Uruchomić Coolify.

## 6. Błędy

- `-l nieznana`: błąd, żadnych zmian.
- Zatrzymany Coolify albo pusty token: błąd przed zmianami na VPS.

## Cofnięcie

Odtworzyć VPS przez Terraform bez uruchamiania playbooka i usunąć serwer z Coolify. Unieważnić oba
tokeny.
