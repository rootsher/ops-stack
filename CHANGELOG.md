# Changelog

Wszystkie istotne zmiany w tym repozytorium. Format: [Keep a Changelog](https://keepachangelog.com/pl/1.1.0/).
`ops-stack` nie ma wydań z numerami: wpisy są datowane i odpowiadają scalonym PR-om. Szczegóły każdej zmiany są w
`specs/<numer>-*/`, a decyzje w [docs/adr/](docs/adr/).

## [Unreleased]

### Added

- Kopie baz apek na Backblaze B2: ciągła archiwizacja WAL przez WAL-G 3.0.9 (odtworzenie do dowolnej chwili z 14 dni)
  i cotygodniowy `pg_dump` trzymany 12 miesięcy. Wszystko szyfrowane kluczem GPG, którego część prywatna jest tylko
  w KeePassXC ([#4](https://github.com/rootsher/ops-stack/issues/4), [ADR-0012](docs/adr/0012-app-database-backups-with-wal-g-on-b2.md),
  [ADR-0013](docs/adr/0013-one-gpg-key-pair-private-key-offline.md)).
- Polecenie `app-backup` na VPS-ie: `status`, `list`, `restore`, `restore-dump`, `promote`, `discard`; timer co godzinę.
- Terraform: osobny prywatny bucket `example-app-<nazwa>` i klucz bez prawa kasowania dla każdej apki; retencję
  egzekwują reguły cyklu życia B2.
- Panel "Backup" w dashboardzie Grafany.
- Audyt kopii z zewnątrz (`.github/workflows/backup-audit.yml`, co 6 godzin): kluczem tylko do listowania wykrywa
  przedwcześnie ukryte i nadpisane pliki, zmienione reguły retencji i stare kopie, niezależnie od VPS-a i PC.
- Procedury w `SETUP.md`: pomyłka w danych, stary stan, utracony VPS, przejęty VPS.
- `README.md`, ten changelog i [ADR-y](docs/adr/).

### Changed

- Stan Terraform przeniesiony z dysku do wersjonowanego bucketu B2 `example-terraform-state`, bez blokady
  ([ADR-0011](docs/adr/0011-terraform-state-in-b2-without-lock.md), zastępuje [ADR-0004](docs/adr/0004-terraform-state-on-the-operator-machine.md)).
- Apki łączą się z bazą jako zwykła rola `app`, nie superuser ([ADR-0014](docs/adr/0014-apps-use-a-plain-database-role.md)).
  `new-app.yml` tworzy bazę z archiwizacją WAL i odmawia użycia bazy założonej bez kopii.

### Security

- Odtwarzanie traktuje dane z B2 jak niezaufane (klucz VPS-a może pisać): klucz prywatny jest tylko w kontenerze, który
  pobiera i odszyfrowuje, nigdy obok Postgresa ani `pg_restore`; odtworzona baza startuje bez sieci, bez klucza i bez
  bibliotek z konfiguracji kopii; `pg_restore` działa jako `app`; `promote` bierze konfigurację z żywej bazy.
- Sesje superusera `app-backup` mają wyłączone wyzwalacze zdarzeń i `search_path=pg_catalog`.
- Użytkownik `alloy` na VPS-ie dostaje stały uid 64990, inny niż Postgres w kontenerze (999).
- Bucket kopii ma `prevent_destroy`. Nazwy z bucketu są filtrowane, zanim trafią do terminala.
- Procedura "Przejęty VPS" w `SETUP.md`: najpierw wymiana klucza, odtwarzanie tylko na nowym serwerze i do chwili
  sprzed przejęcia.

### Fixed

- `new-app.yml` wdraża apkę ponownie, gdy jej ostatni deploy jest starszy niż baza (nowy `DATABASE_URL`), także po
  przerwanym przebiegu.
- `app-backup`: `restore`, `restore-dump`, `list` i `promote` działają przy zatrzymanej żywej bazie; `restore latest`;
  odmowa przy braku miejsca na dysku; `status=fail reason=db|busy` zamiast braku wpisu; po `promote` historia nowej osi
  czasu trafia do B2.

## 2026-10-08

### Added

- Codzienna zaszyfrowana kopia bazy Coolify (restic -> B2) i odtworzenie jednym poleceniem na nowym PC
  ([#12](https://github.com/rootsher/ops-stack/pull/12), [ADR-0010](docs/adr/0010-restic-backup-of-the-coolify-database.md)).
- Szablon `rootsher/app-template`, wspólne CI `app-ci.yml` i `new-app.yml`: repo, DNS, Coolify, webhook i pierwszy
  deploy jednym poleceniem ([#11](https://github.com/rootsher/ops-stack/pull/11), [ADR-0009](docs/adr/0009-shared-app-template-and-ci.md)).
- Wspólny baseline VPS w Ansible: Docker z logami do journald, Grafana Alloy, wpis serwera w Coolify; logi i metryki
  w Grafana Cloud, jeden dashboard z wyborem apki ([#10](https://github.com/rootsher/ops-stack/pull/10),
  [ADR-0007](docs/adr/0007-ansible-baseline-on-every-app-vps.md), [ADR-0008](docs/adr/0008-grafana-cloud-for-telemetry.md)).

### Fixed

- `new-app.yml` jest bezpieczne, gdy zasoby Coolify zostały usunięte i utworzone ponownie.
- Alloy nie wysyła logów kontenera Coolify Sentinel.

## 2026-08-03

### Added

- Coolify uruchamiany lokalnie przez Docker Compose, porty tylko na `127.0.0.1`; Cloudflare Tunnel przepuszcza
  wyłącznie ścieżkę webhooka GitHuba ([#8](https://github.com/rootsher/ops-stack/pull/8),
  [ADR-0005](docs/adr/0005-local-coolify-with-webhook-only-tunnel.md)).
- Terraform: jeden VPS Hetzner na apkę, zapora domyślnie blokująca, SSH tylko z adresów operatora, HTTP(S) tylko z
  Cloudflare ([#6](https://github.com/rootsher/ops-stack/pull/6), [ADR-0003](docs/adr/0003-one-hetzner-vps-per-app.md),
  [ADR-0006](docs/adr/0006-layered-network-security.md)).

### Fixed

- Typ serwera `cx22` -> `cx23`, zgodnie z API Hetznera ([#7](https://github.com/rootsher/ops-stack/pull/7)).
- Zapora podpinana przy tworzeniu serwera (`firewall_ids`), bez okna, w którym VPS był otwarty.

## 2026-06-15

### Added

- Założenia projektu: trzy warstwy i zasada, że `ops-stack` nie leży na ścieżce produkcji
  ([ADR-0002](docs/adr/0002-ops-stack-off-the-production-critical-path.md)).

[Unreleased]: https://github.com/rootsher/ops-stack/compare/main...issue-4
