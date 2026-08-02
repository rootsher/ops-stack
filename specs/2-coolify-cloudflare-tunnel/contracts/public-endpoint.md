# Contract: publiczny endpoint

Host: parametr operatora. Protokół: HTTPS (TLS kończy Cloudflare).

| Żądanie | Wynik |
|---|---|
| `POST /webhooks/source/github/events/manual`, push, poprawny `X-Hub-Signature-256` | `Deployment queued.` i nowy deploy |
| to samo, podpis błędny lub brak | odpowiedź o nieudanym uwierzytelnieniu, brak deployu |
| to samo, gdy Coolify nie działa | błąd 5xx od Cloudflare |
| dowolna inna ścieżka, np. `/`, `/login`, `/api/v1/...`, `/webhooks/source/gitlab/events` | 404 z `cloudflared`, żądanie nie dociera do Coolify |
| ścieżka webhooka z dopiskiem, np. `.../manual/` lub `.../manualx` | 404 |

## Adresy lokalne

| Adres | Przeznaczenie |
|---|---|
| `127.0.0.1:8000` | panel i API Coolify |
| `127.0.0.1:6001`, `127.0.0.1:6002` | aktualizacje na żywo i terminal w panelu |

Postgres, Redis i `cloudflared` nie publikują żadnych portów.
