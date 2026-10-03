# Kontrakt: etykiety telemetrii

Z tych nazw korzysta dashboard. Ich zmiana wymaga zmiany `grafana/app-dashboard.json`.

| Dane | Etykiety | Metadane wpisu |
|---|---|---|
| metryki | `app`, `job="node"`, `instance` (nazwa apki) | - |
| logi | `app`, `job="vps"`, `source` = `container` albo `system`, `level` | `unit`, `container` |

- `app` jest zawsze równe nazwie apki z Terraform.
- Nazwa kontenera, identyfikatory i adresy IP nie mogą być etykietami.
- Monitoring PC używa `job="secmon"` i nie ma etykiety `app`, więc nie pojawia się na liście apek.
