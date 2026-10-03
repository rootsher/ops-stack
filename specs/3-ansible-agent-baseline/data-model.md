# Data model: wspólny zestaw agentów na VPS apki

## Apka (host w inwentarzu)

| Pole | Źródło | Uwagi |
|---|---|---|
| nazwa | klucz mapy `apps` w Terraform | nazwa hosta, etykieta `app`, nazwa serwera w Coolify |
| `ansible_host` | `terraform output` -> `ip` | publiczny adres IPv4 |

## Sekrety (`ansible/secrets.yml`)

| Nazwa | Użycie | Trafia na VPS |
|---|---|---|
| `coolify_api_token` | API lokalnego Coolify | nie |
| `grafana_cloud_token` | wysyłka telemetrii | tak, prawa `0640 root:alloy` |

Adresy i identyfikatory użytkowników Loki i Prometheus nie są sekretami; są w `group_vars/all.yml`.

## Serwer w Coolify

| Stan zastany | Działanie |
|---|---|
| brak wpisu o tej nazwie | utworzenie, walidacja |
| wpis, inny adres lub klucz hosta | poprawa, walidacja |
| wpis zgodny, ale nieosiągalny | walidacja |
| wpis zgodny, osiągalny i używalny | nic |
