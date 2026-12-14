# Co musi spełniać apka

Apka z `app-template` spełnia to od razu. Ten plik jest dla apek, które już istnieją i mają działać w tych
samych ramach: jedna apka, jeden VPS, deploy po pushu do `main`. Framework i język są dowolne.

## Wymagane

| Obszar | Wymaganie |
|---|---|
| Nazwa | 1-40 znaków: małe litery, cyfry, `-`; zaczyna się literą, kończy literą lub cyfrą. Repo nazywa się `app-<nazwa>` |
| Branch | `main`; każdy push od razu wdraża, bez czekania na CI |
| Budowanie | `Dockerfile` w katalogu głównym. Budowa bez sekretów, bez bazy i w pamięci VPS (4 GB razem z działającą apką) |
| Port | HTTP na `0.0.0.0:3000`. TLS kończy proxy przed apką |
| `GET /api/health` | 200, gdy proces działa. Nie pyta bazy ani usług zewnętrznych |
| `GET /api/ready` | 200, gdy apka może obsługiwać ruch (z bazą: gdy baza odpowiada), inaczej 503. Bez szczegółów błędu, `Cache-Control: no-store` |
| Obraz | zawiera `wget` lub `curl` (Coolify sprawdza stan z wnętrza kontenera); proces bez roota |
| Konfiguracja | tylko zmienne środowiskowe. Baza: `DATABASE_URL` w postaci `postgres://...`, PostgreSQL 18, bez TLS, w sieci wewnętrznej |
| Rola bazy | `app`: zwykła rola, bez superusera, właściciel bazy `app`. Bez `CREATE EXTENSION` niezaufanych rozszerzeń, bez `COPY ... PROGRAM`, `ALTER SYSTEM` i odczytu plików serwera. Migracje działają z tą rolą |
| Start | najpierw migracje, potem serwer. Błąd migracji lub brak wymaganej zmiennej kończy proces kodem różnym od 0. Całość do ok. 3 minut |
| Zatrzymanie | reaguje na `SIGTERM` (serwer uruchamiany przez `exec`) |
| Sesje | ciasteczka z prefiksem `__Host-`, bez `Domain`; przy zmianach danych sprawdzany `Origin`. Wszystkie apki są pod `example.com`, więc dla przeglądarki to jedna witryna |
| Zaufanie do adresu | ani IP Cloudflare, ani nagłówki `X-Forwarded-*` nie są dowodem tożsamości klienta |
| Logi | na stdout/stderr, bez sekretów i danych osobowych: trafiają do Grafany bez filtrowania |

Apka bez bazy też pasuje: ignoruje `DATABASE_URL`, a `/api/ready` zwraca 200. Pusta baza i tak powstanie.

## Skutki wdrażania bez przerwy

Przez chwilę stara i nowa wersja działają razem, więc:

- migracje muszą być zgodne wstecz; usunięcie lub zmiana nazwy kolumny idzie w osobnym, późniejszym deployu,
- zadania cykliczne w procesie apki mogą się wtedy wykonać dwa razy,
- sesje i cache trzymane tylko w pamięci znikają przy każdym deployu.

Dysk kontenera też znika przy deployu. Pliki użytkowników trzymać w bazie, w zewnętrznym magazynie albo
na wolumenie dodanym ręcznie w Coolify.

## Wspólne CI

`.github/workflows/ci.yml` skopiować z `app-template`. Wspólne CI wymaga dziś projektu npm: pliki
`.nvmrc` i `package-lock.json` oraz skrypty `lint`, `typecheck` i `test`. Testy dostają `DATABASE_URL` do pustej
bazy. CI sprawdza też obraz: oba endpointy, brak roota, błąd startu przy złym `DATABASE_URL` i 503 z
`/api/ready` po zatrzymaniu bazy. Apka bez bazy albo w innym języku potrzebuje własnego CI; deploy od niego nie zależy.

## Przeniesienie istniejącej apki

`new-app.yml` przyjmuje tylko repo utworzone z szablonu, a obcego nie rusza. Dlatego kod przenosi się do nowego repo:

1. Dostosować apkę do tabeli wyżej i sprawdzić obraz lokalnie.
2. Gdy nazwa `app-<nazwa>` jest zajęta przez stare repo, zmienić nazwę starego.
3. Postawić VPS i uruchomić `baseline.yml` oraz `new-app.yml` ([SETUP.md](SETUP.md), krok 9). Pod adresem działa na
   razie czysty szablon.
4. Dodać w Coolify pozostałe zmienne apki. Sekrety tylko jako runtime, nie build.
5. Dane: import przez SSH na VPS do kontenera bazy, przed pierwszym pushem kodu apki. Baza nie jest
   publiczna. Import jako rola `app`, nie `postgres`. Szablon utworzył w niej tabelę `notes` i schemat `drizzle`;
   najpierw je usunąć.
6. W sklonowanym nowym repo zastąpić pliki szablonu kodem apki, zachować `.github/workflows/ci.yml` i zrobić
   push do `main`. Historia starego repo zostaje w starym repo.
7. Sprawdzić `https://<nazwa>-app.example.com/api/ready`, potem dodać w Coolify i Cloudflare własną domenę.
   Rekord musi iść przez proxy Cloudflare, bo zapora VPS wpuszcza tylko ruch z Cloudflare.

Baza jest kopiowana (PITR i zrzuty) przez VPS, niezależnie od `ops-stack`. Odtworzenie: [SETUP.md](SETUP.md), sekcja
"Odtworzenie bazy apki". Pliki na dysku kontenera, także wolumeny dodane ręcznie w Coolify, nie są kopiowane.
