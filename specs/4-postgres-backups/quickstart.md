# Quickstart: uruchomienie i sprawdzenie

Nazwy i klucze: [data-model.md](./data-model.md). Polecenia na VPS-ie: [kontrakt](./contracts/app-backup-cli.md).
Wyniki wpisywane są tutaj po wykonaniu.

## 1. Stan Terraform

1. **Ręcznie** w Backblaze: klucz `terraform-admin` (wszystkie buckety, `Read and Write`), wpisany do
   `terraform/terraform.tfvars` jako `b2_key_id` i `b2_key`. To jedyny krok w panelu.
2. Kluczem `terraform-admin`, przez `uvx b2`: prywatny bucket `example-terraform-state` oraz klucz `terraform-state`
   tylko do niego (`listBuckets,listFiles,readFiles,writeFiles`, bez kasowania). Sekret trafia od razu do pliku
   `~/.config/ops-stack/b2-credentials` (0600), nie na ekran:

   ```ini
   [terraform-state]
   aws_access_key_id = <keyID>
   aws_secret_access_key = <applicationKey>
   ```

3. Kopia lokalnego stanu, `terraform init -migrate-state`, potem `terraform plan -target=module.app`
   (bez bucketów apek, które dochodzą w kroku 2).
4. Pobranie poprzedniej wersji stanu z B2.
5. Próba `use_lockfile = true`.

Od zmiany w `backend.tf` do końca punktu 3 `terraform` i playbooki Ansible nie działają. Apki działają bez zmian.

Oczekiwane: `No changes`; starsza wersja się otwiera; wynik próby blokady trafia do `terraform/NOTES.md`.

**Wynik 2026-10-08**: `No changes` dla istniejących zasobów. W B2 są dwie wersje stanu (4 i 6 zasobów), starsza się otwiera,
a próba jej usunięcia kluczem do stanu kończy się odmową. Blokada: błąd 501, zostaje wyłączona.

## 2. Zasoby apki

`terraform plan`, potem `apply`. Oczekiwane: tylko nowy bucket i klucz, serwer bez zmian.

**Wynik 2026-10-08**: 2 dodane, 0 zmienionych, 0 usuniętych; kolejny `plan`: `No changes`.

## 3. Backup na `demo`

1. Przejście `demo` według planu.
2. `app-backup base`, `dump`, `status`, `list`.
3. Ponowne `baseline.yml` i `new-app.yml`.

Oczekiwane: `status=ok`; druga próba niczego nie zmienia, czas startu bazy ten sam.

**Wynik 2026-12-13**: starą bazę i `DATABASE_URL` usunięto w panelu. Pierwsze `new-app.yml` założyło bazę, ale
aplikacja została na starym adresie: playbook nie wdrażał jej ponownie, gdy miała już udany deploy. Poprawione
(`bfd4a2b`, nowy scenariusz w `ansible/tests/new-app.sh`), aplikacja wdrożona ponownie, `/api/ready` 200. WAL trafia do
B2 od pierwszego startu. Timer sam zrobił pierwszą kopię bazową i zrzut. Ręczne `base` i `dump` przeszły, `status=ok`, `list`
pokazuje po dwie kopie i dwa zrzuty. Ponowne `baseline.yml` i `new-app.yml`: `changed=0`, czas startu bazy ten sam.

## 4. Odtworzenie do chwili

1. Zapisać notatkę A, zanotować czas T, zapisać notatkę B, skasować A.
2. `restore 'T'` z kluczem z KeePassXC: jest A, nie ma B.
3. `promote`: apka działa i pokazuje A.

**Wynik 2026-12-13**: A zapisana, T = 13:13:14 UTC, potem B i usunięcie A. `restore '2026-12-13 13:13:14'` z kluczem z
KeePassXC (plik w `/dev/shm`, usunięty po próbach) użyło kopii bazowej sprzed T, której WAL był już w B2. W odtworzonej bazie
jest A, nie ma B. Po `promote` żywa baza ma A, `/api/ready` 200, `status=ok`, stare dane w `app-backup-before-...` (usunięte
po próbie).

## 5. Odtworzenie ze zrzutu

`restore-dump` ostatniego pliku, porównanie liczby wierszy, `discard`.

**Wynik 2026-12-13**: świeży `dump`, potem `restore-dump 2026-12-13T132242Z.dump.lz4`: liczby wierszy jak w żywej bazie
(`notes=1`, `migrations=1`). `discard` usunął kontener i wolumen, żywa baza bez zmian.

## 6. Granice klucza z VPS-a

Kluczem apki: trwałe usunięcie wersji, zmiana reguł bucketa, lista `example-ops-stack` i `example-terraform-state`.
Oczekiwane: cztery odmowy. Potem ukryć plik i odzyskać go kluczem operatora.

**Wynik 2026-12-13** (przez S3 API, jak WAL-G; kontener na `demo`, klucz nie opuścił VPS-a): klucz VPS-a dostał
`AccessDenied` przy trwałym usunięciu wersji, zmianie reguł cyklu życia, usunięciu bucketa i listowaniu
`example-ops-stack` oraz `example-terraform-state`. Zapis, nadpisanie i ukrycie pliku przechodzą. Kluczem
`terraform-admin`: usunięcie znacznika ukrycia przywraca ukryty plik, usunięcie najnowszej wersji przywraca nadpisany. Pliki
próbne (`t018/`) usunięte. Natywne API B2 odrzuca logowanie kluczem VPS-a (`bad_request`, API v3), ale WAL-G go nie używa.

## 7. Rola apki

Jako `app`: `COPY ... TO PROGRAM`, `pg_read_file`, `ALTER SYSTEM`. Oczekiwane: trzy odmowy, a migracje apki przechodzą.

**Wynik 2026-12-13**: `app` nie jest superużytkownikiem. Wszystkie trzy próby kończą się `permission denied`. Migracje
apki przeszły: tabele `drizzle.__drizzle_migrations` i `public.notes` należą do `app`.

## 8. Niezależność

Zatrzymać Coolify na PC na ponad godzinę, zapisać dane w apce. Oczekiwane: nowe pliki WAL w B2 i `status=ok`.

**Wynik 2026-12-13**: Coolify zatrzymane od 13:24 UTC, ponad 70 minut (panel nie odpowiadał). Co 10 minut zapis w bazie apki:
WAL archiwizowany dalej (od `...0E` do `...1A`, ostatni o 14:27), `status=ok` w każdym pomiarze. Usługa timera uruchomiona przy
wyłączonym Coolify: `Result=success`, `status=ok`. Przebieg timera o 14:01 odmówił, bo blokadę trzymał równoległy test
akceptacyjny; blokada jest teraz osobna dla każdego `APP_BACKUP_HOME`.
