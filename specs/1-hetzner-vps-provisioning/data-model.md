# Data Model: Provisioning VPS na Hetznerze z firewallem dla app-*

Nie ma tu bazy danych ani modelu aplikacyjnego - "dane" to zasoby infrastruktury zarządzane
przez Terraform. Poniżej ich atrybuty i zależności, odzwierciedlające Key Entities ze
`spec.md`.

## VPS apki (`hcloud_server`)

| Atrybut | Typ | Wymagane | Opis |
|---|---|---|---|
| `app_name` | string | tak | Nazwa apki; używana jako nazwa serwera i klucz identyfikujący zasób. Musi być niepusta i unikalna w obrębie `var.apps` (wymuszone przez `for_each` po mapie - duplikat klucza jest niemożliwy na poziomie configu). |
| `server_type` | string | nie (default `cx22`) | Typ/rozmiar VPS na Hetznerze. |
| `location` | string | nie (default `fsn1`) | Region Hetznera. |
| `ip` *(output)* | string | - | Publiczny adres IPv4 VPS po utworzeniu. |
| `id` *(output)* | string | - | Identyfikator zasobu VPS na Hetznerze. |

**Relacje**: jeden VPS <-> dokładnie jeden Firewall apki (1:1, `firewall_ids` w zasobie VPS).

**Cykl życia**: tworzony przy dodaniu wpisu do `var.apps` i `terraform apply`; aktualizowany
in-place przy zmianie `server_type`/`location` dla istniejącego wpisu (zgodnie z semantyką
`hcloud_server` - część zmian wymaga odtworzenia zasobu, co jest standardowym zachowaniem
Terraform i nie wymaga dodatkowej logiki w tym module); usuwany przy usunięciu wpisu z mapy i
`terraform apply`/`destroy`.

## Firewall apki (`hcloud_firewall`)

| Atrybut | Typ | Wymagane | Opis |
|---|---|---|---|
| `app_name` | string | tak | Powiązanie z VPS tej samej apki (ta sama nazwa/klucz). |
| `ssh_allowed_ips` | list(string) | tak, brak defaultu | Zakres(y) IP dopuszczone na porcie 22. Pusta/brak wartości = błąd walidacji przed `apply` (FR-004). |
| reguły portów 80/443 | - | - | Stałe, zawsze dopuszczone z `0.0.0.0/0` i `::/0`; niekonfigurowalne w tym issue (poza zakresem: ograniczenie do zakresów Cloudflare). |
| polityka domyślna | - | - | Niejawna: każdy port bez reguły `rule` jest blokowany (natywne zachowanie Hetzner Cloud Firewall, patrz `research.md` sekcja 2). |

**Relacje**: jeden Firewall apki <-> dokładnie jeden VPS apki.

**Cykl życia**: tworzony *przed* VPS i przypinany do niego przez `firewall_ids` na zasobie
`hcloud_server` (nie przez `apply_to` na `hcloud_firewall` - to pierwsze podejście tworzyło
serwer przed firewallem, czyli realne okno bez ochrony; patrz `research.md` sekcja 2), tak żeby
wywołanie API tworzące VPS od razu zawierało firewall, bez okna czasowego bez ochrony
(SC-002); usuwany razem z usunięciem wpisu apki z mapy.

## Konfiguracja apek (`var.apps`)

| Atrybut | Typ | Wymagane | Opis |
|---|---|---|---|
| klucz mapy | string | tak | Nazwa apki - jednoznaczny identyfikator w obrębie root configu. |
| `server_type` | string | nie | Nadpisanie defaultu modułu dla tej apki. |
| `location` | string | nie | Nadpisanie defaultu modułu dla tej apki. |
| `ssh_allowed_ips` | list(string) | tak | Przekazywane do Firewalla apki. |

Brak stanów przejściowych innych niż te wynikające wprost z cyklu Terraform
(create/update-in-place/destroy) - nie ma tu własnej maszyny stanów domenowej.
