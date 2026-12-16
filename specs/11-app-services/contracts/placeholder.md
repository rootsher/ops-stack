# Kontrakt: zaślepka na VPS apki

- Router Traefika z pliku `/data/coolify/proxy/dynamic/ops-stack-placeholder.yaml`: reguła `HostRegexp(`.+`)`,
  `priority: 1`, wejścia `http` i `https` (TLS), usługa `http://ops-stack-placeholder:8080`.
- Kontener `ops-stack-placeholder` w pliku compose proxy, sieć `coolify`, przypięty obraz, nie root, bez portów
  na hoście, `restart: unless-stopped`.
- Odpowiedź na każdą ścieżkę i metodę: `503`, `Content-Type: text/html; charset=utf-8`, `Retry-After: 15`,
  `Cache-Control: no-store`, strona bez zewnętrznych zasobów i bez nazw instalacji ("Trwa aktualizacja" / "Update
  in progress", automatyczne odświeżenie co 15 s).
- Nie przesłania działającej apki: router apki z etykiet Coolify ma wyższy priorytet.
- Logi zaślepki nie trafiają do Grafany jako błędy (access log Traefika już obejmuje te requesty).
