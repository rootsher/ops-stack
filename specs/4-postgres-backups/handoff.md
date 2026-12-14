# Handoff: 4-postgres-backups, 2026-12-13

## Co zrobiono

- Wszystkie zadania T001-T022 w `tasks.md` są zamknięte. PR [#13](https://github.com/rootsher/ops-stack/pull/13), gałąź `issue-4`.
- Na `demo` działa nowa baza z kopiami w B2 (`example-app-demo`), rola `app` i timer `app-backup`. Stara baza bez kopii
  usunięta (dane próbne).
- Próby na żywo (`quickstart.md`, kroki 1-8): stan Terraform w B2, kopie, odtworzenie do chwili i ze zrzutu, granice
  klucza VPS-a, rola `app`, praca przy wyłączonym Coolify.
- Po przeglądzie kodu i audycie bezpieczeństwa: odtwarzanie traktuje dane z B2 jak niezaufane (`82668e9`), `alloy` na
  uid 64990 (`dd91ec5`), ponowny deploy apki z dat w Coolify (`f3ede27`), `prevent_destroy` na bucketach (`f60ae91`),
  blokada w `APP_BACKUP_HOME` (`46b7a3a`).
- Dokumentacja: `SETUP.md`, `APP_CONTRACT.md`, pliki `NOTES.md`, nowe `README.md`, `CHANGELOG.md`, `docs/adr/` (14 ADR).

## Decyzje z tej sesji

- Klucz prywatny nigdy nie trafia do kontenera z Postgresem ani `pg_restore`; odtworzona baza bez sieci (audyt: przejęty
  VPS mógł podrzucić kopię, która wykradłaby klucz).
- `restore latest` dla utraconego VPS-a (do końca zarchiwizowanego WAL).
- ADR-y po angielsku, README i CHANGELOG po polsku (jak reszta dokumentacji dla operatora).
- Niezależny audyt bucketów zrobiony w tym PR: `.github/workflows/backup-audit.yml` co 6 h, klucz B2 `backup-audit` tylko do
  listowania (Terraform), sekrety repo `B2_AUDIT_KEY_ID`/`B2_AUDIT_KEY`. Przebieg na PR: `ok`.
- Repo publiczne: brak sekretów w plikach i historii; przy publicznym repo zaplanowany audyt wyłącza się po 60 dniach
  bez commitów (do dodania mechanizm podtrzymania, jeśli operator zmieni widoczność).

## Stan bramki

`status.yaml`: `approvals.plan: approved`, `stage: handed-off`.

## Co nie działa albo czeka

- Operator: ponowny import `grafana/app-dashboard.json` po merge (zmieniony opis panelu "Backup").

## Następny krok

Przegląd i merge PR #13 przez operatora.
