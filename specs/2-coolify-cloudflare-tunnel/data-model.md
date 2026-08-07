# Data Model: trwałe dane i sekrety

| Element | Gdzie | W Gicie | Utrata oznacza |
|---|---|---|---|
| Baza Coolify (apki, serwery, historia) | wolumen Postgresa | nie | konfigurację od zera |
| Klucze SSH do VPS-ów | wolumen Coolify i baza (zaszyfrowane) | nie | dodanie nowych kluczy na VPS-ach |
| `APP_KEY`, hasła bazy i Redisa, klucze Pusher | `coolify/.env`, `0600`, właściciel root | nie | bez `APP_KEY` sekrety w bazie są nieczytelne |
| Poświadczenia tunelu | plik JSON w `coolify/`, `0600` | nie | utworzenie nowego tunelu |
| Sekret webhooka | Coolify (per aplikacja) i ustawienia repo w GitHubie | nie | wygenerowanie nowego po obu stronach |
| Trasy tunelu, wersje obrazów | `coolify/*.y*ml` | tak | nic, odtwarzalne |

## Relacje

- Jedna aplikacja w Coolify = jedno repo + branch + sekret webhooka + jeden serwer (VPS).
- Jeden tunel obsługuje wszystkie aplikacje: ścieżka jest wspólna, a aplikację wybiera Coolify
  po repozytorium, branchu i podpisie.

## Stany wdrożenia istotne dla testów

`brak webhooka` -> `odrzucony podpis` (bez deployu) albo `Deployment queued` -> `finished` / `failed`.
