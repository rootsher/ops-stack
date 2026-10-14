# Research: backupy Postgres i stan Terraform

Stan na 2026-10-08. "Do sprawdzenia" oznacza rzecz niepotwierdzoną, z próbą w zadaniach.

## R1. Program do PITR: WAL-G 3.0.9

- **Decision**: WAL-G 3.0.9, plik `wal-g-pg-22.04-amd64`, przypięty sumą SHA-256
  `d6795c663894d836ba20840bffe8970aed81bbe25d3151bd4951f6f9c362def9`.
- **Rationale**: każda kopia to osobne pliki, więc retencję może egzekwować B2, a klucz nie potrzebuje prawa kasowania.
  Szyfruje samym kluczem publicznym. Jeden plik zależny tylko od glibc, więc da się go podpiąć do oficjalnego obrazu.
  Build dla 22.04 wymaga starszej glibc niż obraz (trixie) i VPS (24.04).
- **Nie nowszy**: od 3.0.10 `backup-push` rezerwuje nazwę zapisem warunkowym, a B2 zwraca 501
  ([wal-g#2874](https://github.com/wal-g/wal-g/issues/2874)). Zgłaszający potwierdza, że 3.0.8 działa z B2; drugi użytkownik
  potwierdza 3.0.9 na innym magazynie z tym samym ograniczeniem.
- **Alternatives**: pgBackRest jest aktywnie rozwijany, ale sam zarządza retencją (musi kasować), używa klucza symetrycznego i
  wymaga bibliotek spoza obrazu bazy. Własny skrypt z `pg_basebackup`: więcej kodu w najważniejszym miejscu.
- **Sprawdzone 2026-10-08** na PC, PostgreSQL 18.7: kopia bazowa i WAL samym kluczem publicznym, odtworzenie do chwili
  kluczem prywatnym (dane sprzed chwili są, późniejszych nie ma), zapis i odczyt zwykłego pliku przez `wal-g st`.
  Bez klucza prywatnego odczyt się nie udaje, ale WAL-G ponawia próby bardzo długo i nie reaguje na SIGTERM. `app-backup`
  musi więc sprawdzić klucz przed odtwarzaniem.
- **Do sprawdzenia**: praca z B2 kluczem bez `deleteFiles` i bez `readBuckets`.

## R2. Jak program trafia do kontenera

- **Decision**: katalog hosta `/opt/app-backup` podpięty przez API Coolify (`type: file`, `is_directory`, `fs_path`).
- **Rationale**: w Coolify 4.7.10 ścieżka poza katalogiem zasobu wymaga tokenu z prawem `deploy`, które nasz ma.
- **Alternatives**: własny obraz (budowanie, rejestr, aktualizacje przy każdej wersji Postgresa); katalog pośredni i wysyłka z
  hosta (dodatkowy etap, w którym WAL jest tylko na tym samym dysku).
- Certyfikaty CA podaje się z tego samego katalogu (`WALG_S3_CA_CERT_FILE`), bo obraz bazy może ich nie mieć.

## R3. Ustawienia Postgresa i rola apki

- **Decision**: `postgres_conf` ustawiane przy tworzeniu bazy: `archive_mode=on`, `archive_timeout=60`,
  `archive_command='/opt/app-backup/archive-wal "%p"'`. Rolę `app` tworzy skrypt podpięty jako plik hosta
  (`is_host_file`) do `/docker-entrypoint-initdb.d/`, z hasłem ze zmiennej środowiskowej bazy.
- **Rationale**: API nie przyjmuje `init_scripts`. Pliku z treścią podaną przez API nie można tu użyć, bo Coolify czyści ten
  katalog na hoście przed startem bazy. Stała ścieżka skryptu pozwala zmieniać jego treść bez restartu.

- **Zmierzone na VPS-ie**: zapis trafia do magazynu najpóźniej ok. minuty później. Wyjątek: pierwsze 5 minut po każdym starcie
  bazy. Proces, który pilnuje `archive_timeout`, pierwszy raz budzi się dopiero po `checkpoint_timeout` (5 minut).
  Najgorszy przypadek mieści się więc w SC-002.

## R4. Ochrona przed skasowaniem

- **Decision**: klucz z `listBuckets`, `listFiles`, `readFiles`, `writeFiles`; w regułach bucketa 14 dni od ukrycia do usunięcia.
- **Rationale**: trwałe usunięcie wersji wymaga `deleteFiles`, zmiana reguł `writeBuckets` (niedostępne dla klucza
  ograniczonego do bucketa). Nadpisanie tworzy ukrytą wersję. Reguły B2 działają raz na dobę, także gdy VPS nie istnieje.
  Źródła: [uprawnienia kluczy](https://www.backblaze.com/docs/cloud-storage-application-key-capabilities),
  [reguły](https://www.backblaze.com/docs/cloud-storage-lifecycle-rules).
- **Alternatives**: Object Lock. Chroni też przed kluczem Terraform, ale blokuje usunięcie błędnie wysłanych danych.
- **Do sprawdzenia**: odzyskanie ukrytych plików do stanu z wybranej chwili.

## R5. Retencja 14 dni

Odtworzenie do chwili sprzed 14 dni wymaga kopii bazowej starszej niż ta chwila. Przy kopii codziennej ma ona do 15 dni;
16. dzień to zapas na opóźnienie. Kopia bazowa i jej WAL są ukrywane tą samą regułą.

## R6. Stan w B2

- **Decision**: backend `s3` z `endpoints.s3`, `skip_*`, `use_lockfile = false`; klucz w osobnym pliku i profilu.
- **Rationale**: `use_lockfile` opiera się na zapisie warunkowym, a B2 zwraca na niego 501 (patrz R1). Dokumentacja B2 o nim
  nie wspomina.
- **Sprawdzone 2026-10-08**: `use_lockfile = true` kończy się błędem 501 przy `PutObject`; `~` w `shared_credentials_files`
  działa. Klucz musi mieć `listBuckets`, inaczej odczyt pliku zwraca 403, mimo że lista plików działa.

## R7. Zrzut LTR

- **Decision**: `pg_dump -Fc` co tydzień, szyfrowany tym samym kluczem, w `ltr/`.
- **Rationale**: nie zależy od WAL ani wersji Postgresa, więc otworzy się też po latach i po aktualizacji bazy.
