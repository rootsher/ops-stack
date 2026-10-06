# Data model: nazwy i powiązania

`<n>` to nazwa apki: 1-40 znaków, małe litery, cyfry i `-`, zaczyna się literą, kończy literą lub cyfrą.

| Zasób | Nazwa lub wartość | Po czym polecenie go rozpoznaje |
|---|---|---|
| VPS, serwer w Coolify | `<n>` | nazwa z inventory |
| Repo | `rootsher/app-<n>` | `template_repository` = `rootsher/app-template` |
| DNS | `<n>-app.example.com`, A, proxy | nazwa; komentarz `managed by ops-stack` |
| Projekt Coolify | `app-<n>`, środowisko `production` | nazwa |
| Klucz deploy | Coolify `app-<n>-deploy`, GitHub `coolify` (tylko odczyt) | nazwa, potem klucz publiczny |
| Aplikacja | `app-<n>`, branch `main`, port 3000 | nazwa, repo i serwer |
| Baza | `app-<n>-db` | nazwa i serwer |
| Webhook | `push` na `hooks.example.com` | adres |

Więcej niż jeden pasujący zasób: odmowa.

Zmienna `DATABASE_URL`: tylko w czasie działania, nie przy budowaniu.

Stany bazy: utworzona (hasło można zmienić) -> uruchomiona (hasła się nie zmienia).
