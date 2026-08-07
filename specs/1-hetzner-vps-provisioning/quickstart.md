# Quickstart: Provisioning VPS na Hetznerze z firewallem dla app-*

## Wymagania wstępne

- Zainstalowany Terraform CLI (`>= 1.7`).
- Konto Hetzner Cloud z projektem oraz wygenerowanym tokenem API (uprawnienia Read & Write).
- Własny publiczny adres IP (lub zakres), z którego operator łączy się po SSH.

## Bezkosztowa weryfikacja (bez realnych zasobów)

Uruchamiane z katalogu `terraform/`:

```sh
terraform fmt -check -recursive
terraform init -backend=false
terraform validate
```

Następnie z przykładowym `terraform.tfvars` (skopiowanym z `terraform.tfvars.example`, z
dowolnym IP testowym w `ssh_allowed_ips`):

```sh
terraform plan -var-file=terraform.tfvars
```

Oczekiwany efekt: plan pokazuje utworzenie jednego `hcloud_server` i jednego
`hcloud_firewall` na każdy wpis w `var.apps` oraz jednego wspólnego `hcloud_ssh_key`, bez błędów. Jeśli `ssh_allowed_ips` dla
jakiejkolwiek apki jest puste, `plan` MUSI zakończyć się błędem walidacji (patrz
[contracts/module-interface.md](./contracts/module-interface.md)) - to jest dowód na
FR-004/Edge Case #1 bez kontaktu z realnym Hetznerem.

## Manualna weryfikacja end-to-end (realne zasoby, realny koszt)

To jest krok operatora, nie coś, co wykonuje się automatycznie w ramach implementacji  - 
tworzy prawdziwy, płatny VPS na koncie operatora.

1. Ustaw token: `export TF_VAR_hcloud_token=<token z panelu Hetznera>`.
2. Skopiuj `terraform.tfvars.example` -> `terraform.tfvars`, wpisz realny
   `ssh_allowed_ips` (swoje IP) i jedną testową apkę w `apps`.
3. `terraform init && terraform apply -var-file=terraform.tfvars`.
4. Po zakończeniu: odczytaj `terraform output apps` - adres IP i ID muszą być widoczne bez
   zaglądania do panelu Hetznera (SC-004).
5. Sprawdź User Story 2 (Acceptance Scenarios 1-3):
   - Połączenie na port inny niż 22/80/443 z dowolnego adresu -> odrzucone.
   - Port 22 z adresu z `ssh_allowed_ips` -> osiągalny. Zalogować może się tylko Coolify: serwer
     dostaje przy tworzeniu wyłącznie jego klucz.
   - `ssh` na port 22 z innego adresu (np. przez zewnętrzny serwer/VPN) -> odrzucone.
   - Połączenie na port 80 lub 443 wprost na IP serwera -> zablokowane; przez proxy Cloudflare ->
     przechodzi (od issue #2, patrz `terraform/NOTES.md`).
6. Sprawdź User Story 1 Scenario 2: zmień `server_type` dla tej apki w `terraform.tfvars` i
   uruchom ponownie `terraform apply` - zmiana ma zostać odzwierciedlona bez ręcznej
   interwencji w panelu.
7. Sprawdź User Story 3: usuń wpis apki z `apps` w `terraform.tfvars` i uruchom
   `terraform apply` (lub `terraform destroy -var-file=terraform.tfvars`, jeśli to jedyna
   apka) - VPS i firewall mają zniknąć, bez pozostałości w panelu Hetznera.

## Sprzątanie

```sh
terraform destroy -var-file=terraform.tfvars
```
