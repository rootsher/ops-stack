# Research: poziomy logów kontenerów z treści linii

## Próbki z `demo` (2026-12-16, journald, ostatnie 6 h)

| Kontener | PRIORITY | Przykład |
|---|---|---|
| baza (`postgres:18.7-trixie`) | 3 (stderr) | `2026-12-16 09:44:33.983 GMT [29] LOG:  checkpoint starting: time` |
| baza, WAL-G z `archive_command` | 3 (stderr) | `INFO: 2026/12/16 09:41:19.419363 FILE PATH: 000000020000000000000027.lz4` |
| baza, błąd SQL | 3 | `... [39264] ERROR:  function monitoring.pgboss_stats() does not exist ...`, potem `HINT:` i `STATEMENT:` |
| `worker`, `realtime` | 6 (stdout) | `{"level":"info","msg":"worker started",...}` |
| `next` | 6 | zwykły tekst bez poziomu |
| `coolify-proxy` | 6 | JSON access log bez pola `level` |

Wszystkie linie bazy mają dziś `level="error"`.

## Decyzje

### Gdzie ustalać poziom
- Decision: osobny komponent `loki.process "container_level"` między `loki.source.journal` a istniejącym
  `loki.process "journal"`, całość w `stage.match {source="container"}`.
- Rationale: logi systemowe nie przechodzą przez żadną nową regułę (FR-004); osobny komponent da się
  wyciąć z wyrenderowanej konfiguracji i uruchomić w teście na prawdziwym Alloy.
- Alternatives: stages wewnątrz `loki.process "journal"` (test musiałby kopiować reguły odrzucania);
  `loki.relabel` (nie widzi treści linii).

### Rozpoznawanie formatów
- PostgreSQL: `^<data> <czas>[.ułamek] <strefa> \[<pid>\] (<POZIOM>):  ` (prefiks `%m [%p] ` obrazu
  `postgres`, zgodny z próbką).
- WAL-G: `^(INFO|WARNING|ERROR): \d{4}/` (data WAL-G po dwukropku; samo `ERROR:` na początku zwykłej
  linii apki nie wystarczy).
- JSON: `stage.json` z polem `level`, tylko dla linii zaczynających się od `{` (inaczej Alloy loguje
  błąd parsowania przy każdej linii tekstu).
- Wartość wyciągnięta do pola roboczego `content_level`; jedno mapowanie w `stage.template` zapisuje
  wynik do `level`, potem `stage.labels`.

### Brak rozpoznanego poziomu
- Decision: szablon zwraca dotychczasową etykietę `level`, gdy mapowanie nie zna wartości.
- Rationale: `loki.process` wkłada etykiety wpisu do mapy wyciągniętych wartości, więc `{{ .level }}`
  to poziom z journald. Sprawdzone lokalnie na Alloy v1.22.0: linia bez poziomu na stderr zostaje
  `error`, JSON z `"level":"verbose"` zostaje przy journald, `FATAL` daje `crit`.
- Alternatives: pusty wynik i `stage.labels` (pusta wartość usuwa etykietę `level`, odrzucone).

### Nazwa najwyższego poziomu
- Decision: `crit`, nie `critical` z issue.
- Rationale: Alloy nadaje logom systemowym słowa journald (`error`, sprawdzone lokalnie dla
  PRIORITY=3; `crit` dla 2); jeden słownik dla obu źródeł. Grafana koloruje oba warianty.

### Linie pomocnicze PostgreSQL
- Decision: `DETAIL`, `HINT`, `STATEMENT`, `CONTEXT`, `LOCATION`, `QUERY` → `info`.
- Rationale: należą do linii głównej z prawdziwym poziomem; liczba linii `error` odpowiada liczbie
  błędów. Alternatywa (`error` dla wszystkich) zawyżałaby panel trzykrotnie przy każdym błędzie.

### Test
- Decision: w `ansible/tests/offline.sh` wyciąć `loki.process "container_level"` z wyrenderowanej
  konfiguracji, podłączyć `loki.source.api` (127.0.0.1, tylko w teście) i `loki.echo`, wysłać próbki z
  tabeli w `contracts/log-levels.md` i porównać etykiety. Bez binarki `alloy`: `skip`, jak `alloy validate`.
- Rationale: grep po konfiguracji nie sprawdza zachowania; to samo Alloy co na VPS.
