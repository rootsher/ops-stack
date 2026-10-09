# Quickstart: uruchomienie i sprawdzenie

Nazwy i klucze: [data-model.md](./data-model.md). Polecenia na VPS-ie: [kontrakt](./contracts/app-backup-cli.md).
Wyniki wpisywane są tutaj po wykonaniu.

## 1. Stan Terraform

1. **Ręcznie** w Backblaze (region EU Central):
   - prywatny bucket `example-terraform-state`, "Keep all versions",
   - klucz `terraform-admin`: wszystkie buckety, `Read and Write`.

   Klucz do stanu robi się w terminalu, bo panel nie pozwala odebrać mu prawa kasowania. Polecenia proszą o klucz
   `terraform-admin`, a na końcu wypisują nowy:

   ```bash
   export B2_ACCOUNT_INFO=/dev/shm/b2-account
   uvx b2 account authorize
   uvx b2 key create --bucket example-terraform-state terraform-state listFiles,readFiles,writeFiles
   rm -f /dev/shm/b2-account
   ```
2. **Ręcznie** zapisać klucze. Pierwszy do `~/.config/ops-stack/b2-credentials` (prawa 0600):

   ```ini
   [terraform-state]
   aws_access_key_id = <keyID>
   aws_secret_access_key = <applicationKey>
   ```

   Drugi do `terraform/terraform.tfvars` jako `b2_key_id` i `b2_key`.
3. Kopia lokalnego stanu, `terraform init -migrate-state`, potem `terraform plan -target=module.app`
   (bez bucketów apek, które dochodzą w kroku 2).
4. Pobranie poprzedniej wersji stanu z B2.
5. Próba `use_lockfile = true`.

Od zmiany w `backend.tf` do końca punktu 3 `terraform` i playbooki Ansible nie działają. Apki działają bez zmian.

Oczekiwane: `No changes`; starsza wersja się otwiera; wynik próby blokady trafia do `terraform/NOTES.md`.

## 2. Zasoby apki

`terraform plan`, potem `apply`. Oczekiwane: tylko nowy bucket i klucz, serwer bez zmian.

## 3. Backup na `demo`

1. Przejście `demo` według planu.
2. `app-backup base`, `dump`, `status`, `list`.
3. Ponowne `baseline.yml` i `new-app.yml`.

Oczekiwane: `status=ok`; druga próba niczego nie zmienia, czas startu bazy ten sam.

## 4. Odtworzenie do chwili

1. Zapisać notatkę A, zanotować czas T, zapisać notatkę B, skasować A.
2. `restore 'T'` z kluczem z KeePassXC: jest A, nie ma B.
3. `promote`, start bazy: apka działa i pokazuje A.

## 5. Odtworzenie ze zrzutu

`restore-dump` ostatniego pliku, porównanie liczby wierszy, `discard`.

## 6. Granice klucza z VPS-a

Kluczem apki: trwałe usunięcie wersji, zmiana reguł bucketa, lista `example-ops-stack` i `example-terraform-state`.
Oczekiwane: cztery odmowy. Potem ukryć plik i odzyskać go kluczem operatora.

## 7. Rola apki

Jako `app`: `COPY ... TO PROGRAM`, `pg_read_file`, `ALTER SYSTEM`. Oczekiwane: trzy odmowy, a migracje apki przechodzą.

## 8. Niezależność

Zatrzymać Coolify na PC na ponad godzinę, zapisać dane w apce. Oczekiwane: nowe pliki WAL w B2 i `status=ok`.
