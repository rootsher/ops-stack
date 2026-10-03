# Implementation Plan: Szablon apki i dodawanie nowej apki jednym poleceniem

**Branch**: `issue-9` | **Date**: 2026-10-08 | **Spec**: [spec.md](./spec.md)

## Summary

Powstają trzy rzeczy:

1. **Repo `rootsher/app-template`** (prywatne, oznaczone jako szablon): minimalna apka Next.js + React +
   Node + Postgres z Dockerfile, migracjami, dwoma endpointami stanu i testami.
2. **Wspólne CI** w `ops-stack/.github/workflows/app-ci.yml`. Apki mają tylko krótki plik, który się do
   niego odwołuje.
3. **Polecenie** `uv run ansible-playbook new-app.yml -l <nazwa>` w `ansible/`. Tworzy repo, klucz
   deploy, DNS, bazę i aplikację w Coolify, webhook, a na końcu wdraża i czeka, aż apka odpowie.

Potem to samo polecenie stawia `app-demo` od nowa, już z szablonu. To jednocześnie test całości.

## Technical Context

**Język i wersje**: TypeScript, Node 24 LTS (tak jak na PC), Next.js 16, React 19, PostgreSQL 18. Dokładne
wersje przypina `package-lock.json`; obrazy mają przypięty tag.

**Zależności**: w szablonie `next`, `react`, `pg`, `drizzle-orm`; do budowania i testów `drizzle-kit`,
`esbuild`, `vitest`, `eslint`. W `ops-stack` nic nowego: Ansible, `gh`, `ssh-keygen`.

**Testy**: w szablonie Vitest z prawdziwym Postgresem oraz próba gotowego obrazu w CI; w `ops-stack`
`ansible/tests/offline.sh` z atrapami API; na końcu prawdziwe wdrożenie `demo`.

**Środowisko**: VPS Hetzner (2 vCPU, 4 GB RAM) zarządzany przez Coolify 4.7.10. Obraz buduje się na VPS.

**Ograniczenia**: `ops-stack` poza ścieżką krytyczną; token Coolify bez prawa odczytu sekretów i bez prawa
usuwania; Docker na PC tylko przez `sudo`.

## Constitution Check

| Zasada | Ocena |
|---|---|
| I. Prostota | OK. Bez nowego narzędzia: polecenie używa istniejącego inventory, Vaulta i wywołań API z #3. Szablon bez logowania, biblioteki UI i monorepo. |
| II. Zmiany weryfikowalne | OK. Testy w CI, test offline playbooka i wdrożenie `demo` według `quickstart.md`. |
| III. Jawność decyzji | OK. Decyzje w `research.md`, pułapki w `ansible/NOTES.md` i README szablonu. |

Po fazie projektowej bez zmian, brak odstępstw.

## Jak to działa

### Szablon

- `GET /api/health`: proces żyje, bez pytania bazy. Używa go Coolify przy wdrożeniu.
- `GET /api/ready`: sprawdza bazę; 200 albo 503, bez szczegółów błędu.
- Migracje to pliki SQL w repo. Kontener przy starcie najpierw je stosuje, potem uruchamia serwer. Gdy
  migracja się nie uda, nowy kontener nie wstaje, a Coolify zostawia stary. Pole "pre-deployment command"
  w Coolify się nie nadaje: działa w starym kontenerze, który nie ma nowych migracji.
- Skutek dla autora apki: przez chwilę stara wersja działa na nowym schemacie, więc migracje muszą być
  zgodne wstecz. README to opisuje.
- Obraz wieloetapowy, serwer działa jako użytkownik `node`. Budowanie nie potrzebuje bazy ani sekretów.

### Wspólne CI

- Kroki: instalacja, lint, typy, testy z Postgresem, budowa obrazu, uruchomienie obrazu i sprawdzenie obu
  endpointów.
- Apki odwołują się do `@main`, więc zmiana działa wszędzie od razu. Błąd w tym pliku też psuje CI
  wszystkich apek, ale nie wdrożenia (decyzja A).
- `ops-stack` jest prywatny, więc trzeba raz włączyć dostęp do jego workflow dla innych repo właściciela.
  Wyłączony PC nie ma na to wpływu: plik leży na GitHubie.

### Polecenie `new-app.yml`

Przed pierwszą zmianą sprawdza: dokładnie jedną apkę w `-l`, poprawną nazwę, logowanie `gh`, tokeny,
serwer w Coolify oraz to, czy istniejące repo, rekord DNS i domena należą do tej apki. Potem po kolei:

| Krok | Przy ponownym uruchomieniu |
|---|---|
| Repo `app-<nazwa>` z szablonu | istnieje i pochodzi z szablonu: bez zmian; inne: odmowa |
| Rekord A `<nazwa>-app.example.com` przez proxy | zgodny: bez zmian; inny, ale utworzony przez polecenie: poprawa adresu; obcy: odmowa |
| Projekt i klucz deploy w Coolify, klucz publiczny w GitHubie (tylko odczyt) | brakującą część uzupełnia z klucza publicznego w Coolify |
| Aplikacja i baza w Coolify, `DATABASE_URL` | hasło można ustawić na nowo tylko, dopóki baza nigdy nie wystartowała; później odmowa |
| Start bazy | działa: bez zmian |
| Webhook z losowym sekretem | istnieje: bez zmian; brak: nowy sekret po obu stronach |
| Pierwszy deploy i czekanie na `/api/ready` przez publiczny adres | był już udany deploy: tylko sprawdzenie |

Polecenie niczego nie usuwa. Sekrety nie trafiają na ekran ani do argumentów procesów; klucz prywatny
powstaje w katalogu tymczasowym w RAM i jest od razu kasowany.

### Baza

Postgres to osobny zasób Coolify na VPS apki, bez publicznego portu. Obraz na Debianie, a nie domyślny
Alpine: #4 będzie potrzebował w nim programu do archiwizacji, a późniejsza zmiana Alpine na Debiana zmienia
sortowanie tekstu i wymaga przebudowy indeksów.

## Przejście `app-demo`

Stare repo i stara aplikacja w Coolify zajmują tę samą nazwę i adres, dlatego:

1. Zmieniam nazwę repo `app-demo` na `app-demo-static` i je archiwizuję. Nic nie ginie.
2. Operator usuwa w panelu Coolify starą aplikację `demo` (token nie ma prawa usuwania).
3. Uruchamiam `new-app.yml -l demo`.

Od kroku 2 do końca kroku 3 `demo-app.example.com` nie działa, szacunkowo do 15 minut.

Nie stawiam drugiego, płatnego VPS do testu. `demo` przechodzi pełną ścieżkę nowej apki: nowe repo, klucz,
baza, aplikacja i webhook. Tworzenie rekordu DNS na żywo nie zostanie wtedy sprawdzone, bo rekord `demo`
już istnieje; pokrywa je test offline.

## Co jest potrzebne od operatora

1. **Token Cloudflare** z uprawnieniem `Zone > DNS > Edit` tylko dla `example.com`, dopisany do
   `ansible/secrets.yml` jako `cloudflare_api_token`.
2. **Usunięcie starej aplikacji `demo`** w panelu Coolify, gdy o to poproszę.
3. Zgoda na ten plan obejmuje zmiany poza tym repo: utworzenie `app-template`, zmianę nazwy i archiwizację
   `app-demo`, utworzenie nowego `app-demo` i udostępnienie workflow z `ops-stack` własnym repozytoriom.

## Ryzyka

- **Kolejność**: CI apek wskazuje na `@main`, więc będzie zielone dopiero po merge'u PR do `ops-stack`.
  Przed merge'em sprawdzam je na gałęzi `issue-9`. Wdrożeń to nie blokuje.
- **Pamięć**: budowanie Next.js na VPS z 4 GB obok działającej apki. Mierzę przy `demo`; jeśli zabraknie,
  dodam swap w baseline albo budowanie poza VPS, ale to osobna decyzja.
- **Zielony deploy z czerwonymi testami** jest możliwy; to świadomy wybór A.
- **Dane w bazie nie mają backupu** do czasu #4.

## Project Structure

```text
ops-stack/
├── .github/workflows/app-ci.yml      # wspólne CI (workflow_call)
├── ansible/
│   ├── new-app.yml                   # polecenie
│   ├── roles/new_app/                # preflight, github, dns, coolify, deploy
│   ├── secrets.example.yml           # + cloudflare_api_token
│   ├── tests/offline.sh              # + przypadki new-app na atrapach API
│   └── NOTES.md
└── specs/9-app-template/

app-template/                         # osobne repo
├── .github/workflows/ci.yml          # tylko odwołanie do wspólnego CI
├── src/app/                          # strona, api/health, api/ready
├── src/db/                           # połączenie, schemat, migrator
├── drizzle/                          # migracje SQL
├── tests/
├── Dockerfile, compose.yaml          # compose: tylko baza do pracy lokalnej, 127.0.0.1
└── README.md
```

**Structure Decision**: `new-app.yml` jest osobnym playbookiem, bo baseline można uruchamiać dla wszystkich
apek naraz, a dodawanie apki dotyczy zawsze jednej i zmienia usługi zewnętrzne.
