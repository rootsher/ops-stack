# Kontrakt: polecenie `app-backup` na VPS-ie

Uruchamia je root na VPS-ie. Kod 0 oznacza sukces. Sekrety nie trafiają na wyjście ani do argumentów.

| Polecenie | Działanie |
|---|---|
| `base` | kopia bazowa teraz (timer: codziennie) |
| `dump` | pełny zrzut teraz (timer: co tydzień) |
| `status` | jeden wpis o stanie; kod 1, gdy coś zalega (timer: co godzinę) |
| `list` | klastry, kopie bazowe i zrzuty w B2 |
| `restore '<czas UTC>' [--from <id>]` | baza obok żywej, w stanie z podanej chwili; klucz prywatny na wejściu |
| `restore-dump <plik>` | baza obok żywej, z wybranego zrzutu; klucz prywatny na wejściu |
| `promote` | zamienia żywą bazę na odtworzoną; wymaga zatrzymanej bazy, stare dane zostają |
| `discard` | usuwa odtworzoną bazę bez zmian w żywej |

Zasady:

- `base`, `dump` i `status` bez bazy na VPS-ie: wpis `no database`, kod 0.
- `restore*` nigdy nie zmienia żywej bazy i odmawia, gdy poprzednia odtworzona jeszcze istnieje.
- Odtworzona baza nie wysyła WAL i nie ma portu na zewnątrz.
- `promote` ustawia hasła ról na te, których używa Coolify, więc `DATABASE_URL` pozostaje ważny.

Wpis `status` (dziennik, potem Grafana):

```text
app-backup status=ok wal_age_s=41 wal_pending=0 base_age_h=7 dump_age_d=3
```

`status=fail`, gdy: wysyłka WAL zawodzi lub zalega ponad 15 minut, kopia bazowa ma ponad 26 godzin, zrzut ponad 8 dni.
