# Quickstart: weryfikacja poziomów logów kontenerów

## Offline (PC, bez VPS)

```bash
ansible/tests/offline.sh
```

Oczekiwane: `PASS` dla `alloy validate` i nowego sprawdzenia poziomów (próbki z
`contracts/log-levels.md`). Usunięcie komponentu `loki.process "container_level"` z szablonu daje `FAIL`.

## Na `demo`

1. `ansible-playbook baseline.yml -l demo` (z `ansible/`), drugi przebieg `changed=0`.
2. Wymusić checkpoint i błąd SQL w kontenerze bazy:
   `docker exec <baza> psql -U postgres -c 'CHECKPOINT' -c 'SELECT * FROM no_such_table_issue3'`.
3. W Grafanie (Explore, Loki):
   - `{app="demo", job="vps", source="container"} |= "checkpoint complete"` → `level="info"`;
   - `{app="demo", job="vps", source="container", level="error"} |= "no_such_table_issue3"` → jedna linia
     `ERROR:`, linia `STATEMENT:` ma `info`.
   - `sum by (level) (count_over_time({app="demo", job="vps", source="container"} [1h]))` po godzinie:
     `error` to mniej niż 5% linii bazy (SC-001).
4. Zestaw nazw etykiet: `{app="demo", job="vps"}` w Explore → `app`, `job`, `source`, `level` jak przed zmianą.

## Wynik na `demo` (2026-12-16)

- `baseline.yml -l demo`: pierwszy przebieg `changed=2` (konfiguracja Alloy, przeładowanie), drugi `changed=0`.
- Ta sama linia `checkpoint complete` przed zmianą `level="error"`, po zmianie `level="info"`.
- Wymuszony błąd SQL: linia `ERROR:` ma `level="error"`, `STATEMENT:` ma `level="info"`.
- WAL-G `INFO: ... FILE PATH` przed zmianą `error`, po zmianie `info`.
- Nazwy etykiet logów bez zmian (`app`, `job`, `source`, `level`; `unit` i `container` jako metadane).
- Pierwsze minuty po zmianie: jedyna linia kontenera z `error` to wymuszony błąd SQL. Pomiar godzinny SC-001 do
  odczytania w panelu "Log lines by level".
