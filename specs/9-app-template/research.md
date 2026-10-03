# Research: szablon apki i polecenie new-app

Źródła: kod Coolify `v4.7.10` (`ApplicationsController`, `DatabasesController`, `SecurityController`,
`ApplicationDeploymentJob`, `Webhook/Github`), rejestr npm, Docker Hub i GitHub API, stan z 2026-10-08.

## 1. Narzędzie polecenia

- **Decision**: playbook Ansible `new-app.yml` obok `baseline.yml`.
- **Rationale**: inventory, Vault z tokenem Coolify i wywołanie API bez wycieku tokenu już istnieją.
- **Alternatives considered**: skrypt bash (powtarza obsługę sekretów i API); Terraform (sekrety trafiłyby do
  pliku stanu, a repo z szablonu i Coolify wymagałyby nowych providerów).

## 2. Miejsce wspólnego CI

- **Decision**: reusable workflow w `ops-stack`, odwołanie `@main`, dostęp dla repo tego samego właściciela.
- **Rationale**: jedno miejsce, zmiana działa bez edycji apek (FR-006). Dziś dostęp ma wartość `none`.
- **Alternatives considered**: osobne repo na workflow (kolejne repo bez korzyści); tag `v1` (każda zmiana
  wymaga przesuwania tagu); kopia w szablonie (rozjeżdża się).

## 3. Migracje

- **Decision**: Drizzle, pliki SQL w repo, stosowane przy starcie kontenera przed serwerem.
- **Rationale**: `run_pre_deployment_command()` działa w kontenerze starej wersji, więc nie widzi nowych
  migracji. Start w nowym kontenerze wstrzymuje ruch do czasu ich wykonania; błąd zostawia starą wersję.
- **Alternatives considered**: pre-deployment command (jak wyżej); migracje z CI (baza nie jest publiczna);
  Prisma (osobny etap generowania i większy obraz); sam `pg` (brak typów zapytań).

## 4. Kontrola stanu

- **Decision**: Coolify sprawdza `/api/health` bez bazy; `/api/ready` sprawdza bazę.
- **Rationale**: chwilowa awaria bazy nie ma oznaczać kontenera jako zepsutego. Przy wdrożeniu bazę i tak
  sprawdzają migracje. Rolling update wymaga braku mapowanych portów i stałej nazwy kontenera.

## 5. Baza

- **Decision**: zasób PostgreSQL w Coolify, obraz `postgres:18.x-trixie`, bez publicznego portu.
- **Rationale**: Coolify obsługuje układ katalogów PostgreSQL 18. Debian zamiast Alpine z powodu #4 i
  różnic sortowania między bibliotekami C.
- **Alternatives considered**: Docker Compose z apką i bazą (Coolify nie robi wtedy rolling update).

## 6. Sekrety przy wznowieniu

- **Decision**: token Coolify zostaje bez `read:sensitive`. Polecenie samo losuje hasło bazy i sekret
  webhooka, a przy wznowieniu losuje je ponownie, zamiast odczytywać.
- **Rationale**: hasło działa dopiero od pierwszego startu bazy, więc wcześniej zmiana jest bezpieczna.
  Coolify zwraca klucz publiczny, dzięki czemu klucz w GitHubie można uzupełnić bez klucza prywatnego.

## 7. GitHub

- **Decision**: `gh api` z istniejącym logowaniem. Zakres `repo` obejmuje repozytoria, klucze i webhooki.
- **Do potwierdzenia uruchomieniem**: czy kopiowanie szablonu z plikiem workflow wymaga zakresu `workflow`.
  Jeśli tak, operator wykona raz `gh auth refresh -s workflow`.

## 8. Wersje

- **Decision**: Node 24 (domyślny na PC). Next.js 16.5, React 19.3, Drizzle 0.45, Vitest 5.
- **Do potwierdzenia uruchomieniem**: zgodność TypeScript 7 i ESLint 10 z Next.js; w razie problemu
  poprzednie główne wersje.
