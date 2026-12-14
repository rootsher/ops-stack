# Implementation Plan: Backupy Postgres apek (PITR + LTR) i zdalny stan Terraform

**Branch**: `issue-4` | **Date**: 2026-10-08 | **Spec**: [spec.md](./spec.md)

## Summary

Cztery części, w tej kolejności:

1. **Stan Terraform w B2.** Osobny bucket i klucz, przeniesienie obecnego stanu.
2. **Bucket i klucz dla każdej apki**, tworzone przez Terraform razem z VPS-em. Klucz nie może trwale kasować.
3. **Rola `backup` w `baseline.yml`.** WAL-G na VPS-ie: zmiany na bieżąco, codzienna kopia bazowa, tygodniowy zrzut.
   Wszystko uruchamia systemd na VPS-ie.
4. **`new-app.yml`**: baza z włączoną archiwizacją i zwykłą rolą dla apki.

Na końcu odtworzenie na `demo`, do chwili i ze zrzutu, oraz aktualizacja dokumentacji.

## Technical Context

**Narzędzia**: Terraform 1.17 z providerem `Backblaze/b2` 0.15, Ansible (jak dotąd), WAL-G **3.0.9**, systemd, GPG.

**Środowisko**: VPS Ubuntu 24.04, baza `postgres:18.7-trixie` uruchamiana przez Coolify 4.7.10.

**Testy**: `terraform validate` i `plan`, `ansible/tests/offline.sh` z atrapą Coolify, test skryptów z prawdziwym
Postgresem 18, na końcu próby na `demo` według [quickstart.md](./quickstart.md).

**Ograniczenia**: backup nie zależy od `ops-stack`; token Coolify nie może usuwać ani odczytywać sekretów; Docker na PC
tylko przez `sudo`.

## Constitution Check

| Zasada | Ocena |
|---|---|
| I. Prostota | OK. Jeden program do obu rodzajów kopii, jeden skrypt, retencja jako ustawienie bucketa. Bez własnego obrazu bazy i rejestru. |
| II. Zmiany weryfikowalne | OK. Każde kryterium z issue ma próbę w `quickstart.md`. |
| III. Jawność decyzji | OK. Uzasadnienia w `research.md`, pułapki w `terraform/NOTES.md` i `ansible/NOTES.md`. |

Po fazie projektowej bez zmian, brak odstępstw.

## Jak to działa

### Stan Terraform

- Bucket `example-terraform-state` (EU Central), backend `s3`. Klucz leży w `~/.config/ops-stack/b2-credentials` (0600),
  więc `terraform` i `inventory.sh` działają bez dodatkowych zmiennych.
- B2 zachowuje każdą wersję pliku, a klucz do stanu nie ma prawa kasowania. Poprzednią wersję można pobrać.
- **Blokady stanu nie będzie.** `use_lockfile` wymaga zapisu warunkowego, na który B2 odpowiada błędem 501. Potwierdzę to
  na żywo i opiszę; zasada: nie uruchamiać dwóch `apply` naraz.
- Lokalny plik stanu usuwam dopiero po `plan` bez zmian i udanym pobraniu starszej wersji.

### Bucket i klucz apki

- Bucket `example-app-<nazwa>`, w nim `pitr/` i `ltr/`.
- Klucz ograniczony do tego bucketa: lista, odczyt i zapis plików. Bez `deleteFiles` i bez zmiany ustawień bucketa.
- Stare pliki usuwa sam B2:

| Dane | Ukrycie po wysłaniu | Trwałe usunięcie |
|---|---|---|
| `pitr/` | 16 dni (okno 14 dni + zapas na kopię bazową) | 14 dni po ukryciu |
| `ltr/` | 365 dni | 14 dni po ukryciu |

- Przejęty VPS może plik ukryć lub nadpisać, ale nie usunąć. **Operator ma wtedy 14 dni na odzyskanie** poprzednich wersji.
- Object Lock odrzucam: nie wydłuża tego czasu bez wydłużenia samej blokady, a pomyłki w ustawieniach nie da się cofnąć
  przed jej końcem.

### Szyfrowanie

- Jedna para kluczy GPG dla wszystkich apek. Publiczny leży w repo i na VPS-ach, **prywatny tylko w KeePassXC**.
- Przejęty VPS nie odczyta więc nawet własnych starych kopii. Przy odtwarzaniu klucz prywatny trafia na chwilę do RAM serwera.
- **Utrata klucza prywatnego oznacza utratę wszystkich kopii.** Próba odtworzenia używa egzemplarza z KeePassXC.

### Praca na VPS-ie

| Co | Kiedy |
|---|---|
| wysłanie zmian (WAL) | najpóźniej 60 s po zapisie |
| kopia bazowa | codziennie |
| pełny zrzut `pg_dump` | co tydzień |
| wpis o stanie backupu w dzienniku | co godzinę |

- Katalog `/opt/app-backup` (program, konfiguracja, klucz B2) jest podpięty do kontenera bazy. Obraz bazy zostaje oficjalny,
  a zmiana konfiguracji nie wymaga restartu bazy.
- Pliki w B2 leżą pod identyfikatorem klastra, więc nowa baza na odtworzonym VPS-ie nie miesza się ze starą.
- Gdy B2 nie odpowiada, Postgres trzyma WAL na dysku i ponawia wysyłkę. Widać to w godzinnym wpisie i na wykresie dysku.
- VPS bez bazy: zadania kończą się poprawnie z wpisem "no database".
- Dashboard `Apps` dostaje jeden panel z wpisami o backupie.

### Baza i rola apki

- Superuserem jest `postgres`, jego hasła apka nie zna. Apka łączy się jako `app`, właściciel bazy `app`; migracje działają
  jak dotąd, a polecenia systemowe i odczyt plików serwera są dla niej zablokowane.
- Rolę tworzy skrypt uruchamiany tylko przy pierwszym starcie bazy. `DATABASE_URL` wygląda tak samo jak dziś.
- `new-app.yml` sprawdzi przez SSH, czy `baseline.yml` zainstalował już backup. Bez tego odmówi utworzenia bazy.

### Odtwarzanie

Polecenie `app-backup` na VPS-ie ([kontrakt](./contracts/app-backup-cli.md)):

1. `restore '<czas>'` lub `restore-dump <plik>` stawia **osobną** bazę obok działającej. Żywa baza jest nietknięta.
2. Operator sprawdza dane.
3. `promote` zamienia bazy. Stare dane zostają na serwerze jako osobny wolumen.

## Przejście `demo`

Obecna baza `demo` ma apkę jako superusera i nie ma archiwizacji. Dane są do skasowania, więc:

1. Operator usuwa w panelu Coolify bazę `app-demo-db` i zmienną `DATABASE_URL` (token nie ma prawa usuwania).
2. Uruchamiam `baseline.yml -l demo`, potem `new-app.yml -l demo`.
3. Wdrażam apkę ponownie, żeby dostała nowy `DATABASE_URL`.

`demo-app.example.com` nie działa od kroku 1 do 3, szacunkowo do 15 minut.

## Co jest potrzebne od operatora

1. **Bucket `example-terraform-state`** (prywatny, EU Central) i klucz tylko do niego.
2. **Klucz B2 dla Terraform** z prawem tworzenia bucketów i kluczy, wpisany do `terraform/terraform.tfvars`.
3. **Klucz prywatny GPG do KeePassXC.** Podam polecenia; klucz powstaje w RAM.
4. **Usunięcie bazy `demo`** w panelu, gdy o to poproszę.
5. **Import dashboardu** w Grafanie.

Zgoda na plan obejmuje `terraform apply` tworzące bucket i klucz `demo`, `baseline.yml` i `new-app.yml` na `demo` oraz próby
z [quickstart.md](./quickstart.md). Przed `apply` pokażę wynik `plan`; nic innego nie może się w nim zmieniać.

## Ryzyka

- **WAL-G jest przypięty do starszej wersji.** Od 3.0.10 nie robi kopii bazowych do B2
  ([wal-g#2874](https://github.com/wal-g/wal-g/issues/2874)). Zostajemy na 3.0.9 do czasu poprawki.
- **WAL-G 3.0.9 z Postgresem 18 nie jest jeszcze sprawdzony.** To pierwsze zadanie implementacji, zanim powstanie reszta.
  Gdy się nie uda, wracam z nową propozycją zamiast obchodzić problem.
- **Sekrety w stanie Terraform**: klucze B2 apek są w nim jawne. Dlatego osobny bucket i osobny klucz.
- **Bez alertów**: niedziałający backup widać w Grafanie tylko, gdy ktoś spojrzy. Alerty są poza zakresem issue.
- **Włamanie niezauważone ponad 14 dni** może kosztować kopie. Dłuższy czas to większy magazyn; zmiana to jedna liczba.

## Project Structure

```text
terraform/
├── backend.tf                        # stan w B2
├── main.tf, variables.tf, outputs.tf # provider b2, klucze apek jako wynik "sensitive"
├── modules/app-backup/               # bucket, retencja, klucz
└── NOTES.md
ansible/
├── baseline.yml                      # + rola backup
├── new-app.yml, roles/new_app/       # rola app, archiwizacja, sprawdzenie VPS-a
├── roles/backup/                     # WAL-G, app-backup, timery systemd, klucz publiczny
├── tests/                            # + przypadki backupu
└── NOTES.md
grafana/app-dashboard.json            # + panel backupu
SETUP.md, APP_CONTRACT.md, NOTES.md
```

**Structure Decision**: backup jest rolą w istniejącym playbooku, tak jak ustalono w #3. Odtwarzanie działa na VPS-ie, więc
nie wymaga sprawnego Coolify ani Ansible poza końcowym uruchomieniem bazy.
