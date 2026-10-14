# Data model: zasoby, pliki i klucze

`<n>` to nazwa apki, `<id>` to identyfikator klastra Postgresa (stały także po odtworzeniu).

## B2

| Zasób | Nazwa | Dostęp |
|---|---|---|
| Stan Terraform | `example-terraform-state`, plik `ops-stack/terraform.tfstate` | klucz operatora do stanu, bez kasowania |
| Kopie apki | `example-app-<n>` | klucz apki: lista, odczyt, zapis |
| PITR | `pitr/<id>/` (kopie bazowe i WAL) | ukrycie po 16 dniach, usunięcie 14 dni później |
| LTR | `ltr/<id>/<RRRR-MM-DDTGGMMSSZ>.dump.lz4` | ukrycie po 365 dniach, usunięcie 14 dni później |

## Sekrety

| Sekret | Gdzie leży | Skutek utraty |
|---|---|---|
| Klucz GPG prywatny | tylko KeePassXC | **żadnej kopii nie da się otworzyć** |
| Klucz B2 do stanu | `~/.config/ops-stack/b2-credentials` | nowy klucz w panelu |
| Klucz B2 dla Terraform | `terraform/terraform.tfvars` | nowy klucz w panelu |
| Klucz B2 apki | stan Terraform, VPS `/opt/app-backup/mount/walg.env` | Terraform tworzy nowy, potem `baseline.yml` |
| Hasło superusera bazy | Coolify | ustawić nowe na VPS-ie |
| Hasło roli `app` | `DATABASE_URL` w Coolify, zmienna bazy | ustawić nowe w obu miejscach |

## Baza apki

| Element | Wartość |
|---|---|
| Superuser | `postgres` |
| Rola apki | `app`, bez uprawnień specjalnych, właściciel bazy `app` |
| Stany | brak -> działa -> (odtwarzana obok) -> podmieniona |
