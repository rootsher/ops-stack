# Kontrakt: baza tworzona przez `new-app.yml`

Dotyczy Coolify 4.7.10. `<host>` to `/opt/app-backup/mount` na VPS-ie.

## Przed zapisem (preflight)

Gdy bazy jeszcze nie ma albo nigdy nie wystartowała: przez SSH (użytkownik i klucz z inventory) sprawdzić, czy na VPS-ie
istnieją `<host>/archive-wal`, `<host>/init-app-role.sh` i `<host>/walg.env`. Brak: odmowa z poleceniem uruchomienia
`baseline.yml -l <apka>`, zanim cokolwiek powstanie. Dla bazy, która już działała, SSH nie jest potrzebne.

## Baza

| Wywołanie | Treść |
|---|---|
| `POST /databases/postgresql` | jak dotąd, ale `postgres_user: postgres`, `postgres_db: app` i `postgres_conf` (base64) |
| `POST /databases/<uuid>/storages` | `{type: file, is_directory: true, fs_path: <host>, mount_path: /opt/app-backup}` |
| `POST /databases/<uuid>/storages` | `{type: file, is_host_file: true, fs_path: <host>/init-app-role.sh, mount_path: /docker-entrypoint-initdb.d/10-app-role.sh}` |
| `POST` lub `PATCH /databases/<uuid>/envs` | `APP_DB_PASSWORD` = nowe losowe hasło roli `app` |
| `POST /applications/<uuid>/envs` | `DATABASE_URL=postgres://app:<hasło>@<uuid bazy>:5432/app` |

`postgres_conf`:

```text
listen_addresses = '*'
archive_mode = on
archive_timeout = 60
archive_command = '/opt/app-backup/archive-wal "%p"'
shared_preload_libraries = 'pg_stat_statements'
```

Ostatnia linia od issue #7: `pg_stat_statements` dla monitoringu wolnych zapytań (rola `db_monitor`).

## Zasady

- Hasła superusera Ansible nie ustawia ani nie poznaje; losuje je Coolify.
- Wszystko powyżej musi być gotowe, zanim baza wystartuje pierwszy raz: skrypt roli działa tylko wtedy.
- Powtórka po przerwaniu: istniejące podpięcia i zmienne nie są dublowane (`GET /databases/<uuid>/storages`,
  `GET /databases/<uuid>/envs`).
- Baza, która już działała, nie jest zmieniana. Gdy nie ma podpięcia `/opt/app-backup`, polecenie odmawia z wyjaśnieniem, że
  baza powstała przed backupami.
- `DATABASE_URL` zapisane, a baza nigdy nie wystartowała: hasło `app` losuje się od nowa w obu miejscach.
- Gotowa apka: zero zapisów i zero restartów.

## Rola `app` (`init-app-role.sh`)

Loguje się hasłem z `APP_DB_PASSWORD`; `NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS`; właściciel bazy z
`POSTGRES_DB`. Brak zmiennej: błąd, baza nie startuje.
