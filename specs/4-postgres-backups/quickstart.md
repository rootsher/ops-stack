# Quickstart: uruchomienie i sprawdzenie

Nazwy i klucze: [data-model.md](./data-model.md). Polecenia na VPS-ie: [kontrakt](./contracts/app-backup-cli.md).
Wyniki wpisywane są tutaj po wykonaniu.

## 1. Stan Terraform

1. **Ręcznie** w Backblaze: prywatny bucket `example-terraform-state` i klucz tylko do niego; zapis w
   `~/.config/ops-stack/b2-credentials`.
2. Kopia lokalnego stanu, `terraform init -migrate-state`, `terraform plan`.
3. Pobranie poprzedniej wersji stanu z B2.
4. Próba `use_lockfile = true`.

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
