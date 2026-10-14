# Kontrakt: polecenie `app-backup` na VPS-ie

Uruchamia je root na VPS-ie (`/usr/local/sbin/app-backup`). Kod 0 oznacza sukces. Sekrety nie trafiają na wyjście, do
argumentów procesów ani do dziennika.

| Polecenie | Działanie |
|---|---|
| `tick` | to, co robi timer co godzinę: kopia bazowa, gdy ostatnia ma ponad 23 h lub jej brak; zrzut, gdy ostatni ma ponad 167 h lub go brak; potem `status` |
| `base` | kopia bazowa teraz |
| `dump` | pełny zrzut teraz |
| `status` | jeden wpis o stanie; kod 1 przy `status=fail` |
| `list` | identyfikatory klastrów w B2, ich kopie bazowe i zrzuty |
| `restore '<czas>' [--from <id>]` | baza obok żywej, w stanie z podanej chwili; klucz prywatny na stdin |
| `restore-dump <plik> [--from <id>]` | baza obok żywej, z wybranego zrzutu; klucz prywatny na stdin |
| `promote` | zamienia dane żywej bazy na odtworzone, zatrzymując ją i uruchamiając samodzielnie |
| `discard` | usuwa odtworzoną bazę; żywa bez zmian |

## Zasady

- `tick`, `base`, `dump`, `status` bez bazy na VPS-ie: wpis `app-backup: no database`, kod 0.
- Baza to kontener z etykietą `coolify.type=database` i katalogiem `$APP_BACKUP_HOME/mount` podpiętym jako
  `/opt/app-backup`. Więcej niż jeden: błąd.
- Czas: `RRRR-MM-DD GG:MM:SS` w UTC albo z jawną strefą. Niezrozumiały lub przyszły czas: błąd przed zmianami.
- Klucz na stdin jest porównywany (odcisk) z `public.asc`, zanim cokolwiek się zacznie. Leży tylko w tmpfs i znika zawsze,
  także po błędzie i przerwaniu.
- `restore` wybiera najnowszą kopię bazową **zakończoną przed** podaną chwilą, a nie ostatnią. Brak takiej: błąd.
- `restore*` nie zmienia żywej bazy i odmawia, gdy poprzednia odtworzona jeszcze istnieje.
- Nieudane `restore*` pokazuje przyczynę z dziennika Postgresa i sprząta po sobie.
- Odtworzona baza: kontener i wolumen `app-backup-restore`, bez wysyłania WAL, bez portów, z dostępem przez
  `docker exec -it app-backup-restore psql -U postgres app`. Nigdy nie dopuszcza połączeń sieciowych bez hasła.
- `promote`: stare dane trafiają do wolumenu `app-backup-before-<czas>`; hasła ról `postgres` i `app` są ustawiane na te ze
  zmiennych kontenera żywej bazy, więc `DATABASE_URL` pozostaje ważny; na końcu nowa kopia bazowa. Błąd przed startem nowych
  danych przywraca stare.
- Jednocześnie działa jedno polecenie zmieniające stan (blokada).

## Wpis `status`

```text
app-backup status=ok db=<id> wal_pending=0 wal_oldest_pending_s=0 base_age_h=7 dump_age_h=80
```

`base_age_h` i `dump_age_h` mają wartość `none`, gdy kopii jeszcze nie ma. `status=fail` i dodatkowo `reason=<wal|base|dump|storage>`, gdy: WAL czeka na wysłanie ponad 15 minut, archiwizacja jest wyłączona, kopia bazowa ma ponad
26 h lub jej brak, zrzut ponad 192 h lub go brak, magazyn nie odpowiada. Bezczynna baza bez zmian nie jest błędem.

## Pliki na VPS-ie

`$APP_BACKUP_HOME` to domyślnie `/opt/app-backup`. Katalog ma prawa `root:root 0700`, bo numer 999 (Postgres w kontenerze) to
na VPS-ie użytkownik `alloy`. Kontener dostaje tylko podkatalog `mount/`, jako `/opt/app-backup`.

| Plik w `mount/` | Prawa | Rola |
|---|---|---|
| `wal-g` | root 0755 | program |
| `walg` | root 0755 | uruchamia `wal-g` z ustawieniami: `walg pitr\|ltr <polecenie...>` |
| `archive-wal` | root 0755 | `archive_command`: wysyła jeden plik WAL |
| `init-app-role.sh` | root 0755 | rola `app` przy pierwszym starcie bazy |
| `walg.env` | root:999 0640 | `APP_BACKUP_STORE` (`s3://<bucket>` albo `file:///<ścieżka w kontenerze>` w testach), klucz B2, adres |
| `public.asc`, `ca-certificates.crt` | root 0644 | klucz publiczny, certyfikaty (obraz bazy ich nie ma) |

Ścieżki w magazynie: `<store>/pitr/<id>/` i `<store>/ltr/<id>/<RRRR-MM-DDTGGMMSSZ>.dump.lz4`.
