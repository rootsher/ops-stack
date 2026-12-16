# Data model: poziomy logów kontenerów

Brak nowych danych trwałych. Wpis logu w potoku Alloy:

| Pole | Rodzaj | Uwagi |
|---|---|---|
| `app`, `job`, `source` | etykieta | bez zmian |
| `level` | etykieta | wartość wg `contracts/log-levels.md` |
| `unit`, `container` | metadane wpisu | bez zmian |
| `content_level` | pole robocze w `loki.process` | nie jest etykietą ani metadaną, nie trafia do Loki |
