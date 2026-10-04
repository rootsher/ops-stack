# Contract: czego ops-stack oczekuje od apki

Aktualna, pełna wersja: [APP_CONTRACT.md](../../../APP_CONTRACT.md).

| Element | Wymaganie |
|---|---|
| Budowanie | `Dockerfile` w katalogu głównym, bez sekretów i bez bazy |
| Port | 3000, HTTP |
| `GET /api/health` | 200 `{"status":"ok"}`, gdy proces działa; nie pyta bazy |
| `GET /api/ready` | 200 `{"status":"ok"}` lub 503 `{"status":"unavailable"}`; `Cache-Control: no-store` |
| `DATABASE_URL` | jedyna wymagana zmienna; brak kończy start błędem |
| Start | najpierw migracje, potem serwer; błąd migracji kończy proces kodem różnym od 0 |
| Obraz | zawiera `wget` lub `curl` dla kontroli stanu Coolify; proces bez roota |
| Logi | na stdout/stderr, bez sekretów |

Wspólne CI wymaga skryptów npm: `lint`, `typecheck`, `test`.

Plik CI apki zawiera tylko zdarzenia, `permissions: contents: read` i
`uses: rootsher/ops-stack/.github/workflows/app-ci.yml@main`.
