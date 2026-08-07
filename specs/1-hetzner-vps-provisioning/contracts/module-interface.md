# Kontrakt: moduł Terraform `terraform/modules/app-vps`

> **Aktualizacja (issue #2)**: porty 80/443 są zawężone do zakresów Cloudflare, a serwer dostaje
> klucz SSH Coolify. Stan bieżący: `terraform/NOTES.md`. Dodatkowe wymagane wejścia:
> `ssh_key_ids` (moduł) i `coolify_ssh_public_key` (root).

Jedyny "interfejs" tej funkcji to wejścia/wyjścia modułu Terraform - to one są konsumowane
przez root config (`terraform/`) i, docelowo, przez Ansible (issue #3, poprzez output root
configu).

## Wejścia (`variables.tf` modułu)

| Nazwa | Typ | Wymagane | Default | Walidacja |
|---|---|---|---|---|
| `app_name` | `string` | tak | - | niepusty string |
| `server_type` | `string` | nie | `"cx23"` | - |
| `location` | `string` | nie | `"fsn1"` | - |
| `ssh_allowed_ips` | `list(string)` | tak | *(brak)* | lista niepusta - `apply` MUSI zakończyć się błędem walidacji, jeśli lista jest pusta (realizuje FR-004) |

## Wyjścia (`outputs.tf` modułu)

| Nazwa | Typ | Opis |
|---|---|---|
| `vps_ip` | `string` | Publiczny adres IPv4 utworzonego VPS. |
| `vps_id` | `string` | Identyfikator zasobu VPS na Hetznerze. |

## Wejścia root configu (`terraform/variables.tf`)

| Nazwa | Typ | Wymagane | Default | Opis |
|---|---|---|---|---|
| `hcloud_token` | `string` (sensitive) | tak | - | Token API Hetzner Cloud; przekazywany z zewnątrz (zmienna środowiskowa `TF_VAR_hcloud_token` lub plik `*.auto.tfvars` poza Git), nigdy nie zapisywany w repo. |
| `apps` | `map(object({ server_type = optional(string), location = optional(string), ssh_allowed_ips = list(string) }))` | tak | `{}` | Jeden wpis = jedna apka = jedno wywołanie modułu `app-vps`. |

## Wyjścia root configu (`terraform/outputs.tf`)

| Nazwa | Typ | Opis |
|---|---|---|
| `apps` | `map(object({ ip = string, id = string }))` | Dla każdej apki z `var.apps`: jej `vps_ip` i `vps_id` - dokładnie to, co FR-005 wymaga jako dane gotowe do użycia przez Ansible. |

## Gwarancje kontraktu

- Brak `ssh_allowed_ips` lub pusta lista => `terraform plan`/`apply` kończy się błędem
  walidacji, zero zasobów nie powstaje (FR-004, Edge Case #1).
- Dodanie klucza do `var.apps` i `apply` => dokładnie jeden nowy VPS + jeden nowy firewall
  (FR-001, FR-003).
- Usunięcie klucza z `var.apps` i `apply` => Terraform planuje `destroy` dokładnie dla zasobów
  tej apki, bez wpływu na pozostałe wpisy mapy (FR-007).
- Zmiana pola istniejącego klucza i `apply` => Terraform planuje `update`/`replace` wyłącznie
  dla zasobów tej apki (FR-006).
