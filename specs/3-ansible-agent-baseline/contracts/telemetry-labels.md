# Kontrakt: etykiety telemetrii

Z tych nazw korzysta dashboard. Ich zmiana wymaga zmiany `grafana/app-dashboard.json`.

| Dane | Etykiety | Metadane wpisu |
|---|---|---|
| metryki hosta | `app`, `job="node"`, `instance` (nazwa apki) | - |
| metryki proxy (Traefik) | `app`, `job="traefik"`, `instance` (nazwa apki), stałe `app_url` i `app_repo` | - |
| metryki PostgreSQL | `app`, `job="postgres"`, `instance` (nazwa apki); `pgboss_*`: też `queue` i `state` (specs/11-app-services) | - |
| trace'y (Tempo) | atrybut zasobu `service.name` = nazwa apki, `service.namespace="apps"`, `app.role` (usługa apki) | - |
| logi | `app`, `job="vps"`, `source` = `container` albo `system`, `level` | `unit`, `container` |

- Access log proxy to logi kontenera `coolify-proxy` (JSON, jedna linia na żądanie).
- `app` jest zawsze równe nazwie apki z Terraform.
- Nazwa kontenera, identyfikatory i adresy IP nie mogą być etykietami.
- Monitoring PC używa `job="secmon"` i nie ma etykiety `app`, więc nie pojawia się na liście apek.
- Wartości `level` dla logów kontenerów i sposób ich ustalania (z treści linii) opisuje [kontrakt poziomów](../../3-container-log-levels/contracts/log-levels.md).
