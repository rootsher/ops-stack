# terraform/

Provisionuje jeden Hetzner Cloud VPS + firewall per apka. Moduł: `modules/app-vps/`;
root config tu w `terraform/` instancjonuje go przez `for_each = var.apps` (jeden wpis mapy
= jedna apka). Zob. `specs/1-hetzner-vps-provisioning/` dla pełnego kontekstu (spec, plan,
research, data-model, kontrakt modułu).

## Pułapka: kolejność tworzenia firewalla i serwera

Firewall MUSI być przypięty do VPS przez `firewall_ids` na zasobie `hcloud_server`, nigdy
przez blok `apply_to` na zasobie `hcloud_firewall`. `apply_to` odwołujący się do id serwera
odwraca zależność tak, że Terraform tworzy serwer (realny publiczny IP, zero firewalla)
*przed* firewallem, mimo że oba zasoby są w tym samym `apply` - to realne okno czasowe bez
ochrony, nie teoretyczny niuans (wykryte przez code review, potwierdzone `terraform graph`).
Przy każdej zmianie w `modules/app-vps/main.tf` sprawdź `terraform graph`, że
`hcloud_server.this` zależy od `hcloud_firewall.this`, nie odwrotnie.

## Co jest, a czego nie ma

- Stan Terraform lokalny (brak remote backendu) - zgodne z tym, że `ops-stack` działa
  lokalnie; nie dodawaj backendu bez konkretnej, bieżącej potrzeby.
- Brak CI dla tego katalogu - weryfikacja to ręczne `terraform fmt`/`validate`/`plan`
  (patrz `specs/1-hetzner-vps-provisioning/quickstart.md`).
- Konfiguracja oprogramowania wewnątrz VPS (Docker, Coolify, Alloy, backup agent) to
  osobny etap (Ansible, issue #3) - nie tutaj.
- `terraform.tfvars` (realny, z tokenem) jest gitignored; commituje się tylko
  `terraform.tfvars.example` z fałszywymi, dokumentacyjnymi IP (RFC 5737).

## Zapora i klucze

- Porty 80/443 są otwarte tylko dla zakresów Cloudflare (lista w `modules/app-vps/main.tf`,
  źródło: cloudflare.com/ips). Każda domena apki musi więc iść przez proxy Cloudflare.
- `ssh_allowed_ips` to publiczny adres maszyny `ops-stack`. Gdy dostawca go zmieni, nowe deploye
  staną do czasu poprawki w `terraform.tfvars` i `apply`; działające apki nie ucierpią.
- Klucz publiczny Coolify trafia na serwer tylko przy jego tworzeniu. `ignore_changes` na
  `ssh_keys` chroni istniejący serwer przed odtworzeniem, gdy klucz się zmieni.
- Na nowe serwery trafiają dwa klucze: Coolify (`coolify_ssh_public_key`) i operatora
  (`operator_ssh_public_key`, dla Ansible, `ansible/`). Klucz operatora trafia tylko przy tworzeniu
  serwera. Istniejące serwery go nie dostają przez `apply` (`ssh_keys` jest w `ignore_changes`).
  Odtworzenie istniejącego serwera z kluczem operatora: `terraform apply -replace` (kroki w
  `specs/3-ansible-agent-baseline/quickstart.md`). Usuwa dane na serwerze.
