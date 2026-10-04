# Tasks: Szablon apki i dodawanie nowej apki jednym poleceniem

**Input**: `specs/9-app-template/` (spec, plan, research, data-model, contracts, quickstart)

`app-template/` oznacza osobne repo, lokalnie `../app-template` obok `ops-stack`.

## Phase 1: Wspólne CI i szablon (US1, US3)

**Cel**: apka z szablonu buduje się, przechodzi testy i spełnia `contracts/app-contract.md`.

**Test niezależny**: zielony przebieg wspólnego CI w repo szablonu.

- [X] T001 [US1] Szkielet Next.js z lintem, typami i stroną główną w `app-template/` (`package.json`, `src/app/`)
- [X] T002 [US1] Baza: połączenie, schemat, pierwsza migracja i migrator w `app-template/src/db/` i `app-template/drizzle/`
- [X] T003 [US1] Endpointy `src/app/api/health/route.ts` i `src/app/api/ready/route.ts` według `contracts/app-contract.md`, testy w `app-template/tests/`
- [X] T004 [US1] `app-template/Dockerfile`, `.dockerignore`, `compose.yaml` (baza lokalna) i `README.md`
- [X] T005 [P] [US3] Wspólne CI w `.github/workflows/app-ci.yml`
- [X] T006 [US3] `app-template/.github/workflows/ci.yml`, utworzenie prywatnego repo `rootsher/app-template` jako szablonu, dostęp do workflow z `ops-stack`, zielony przebieg na gałęzi `issue-9`

## Phase 2: Polecenie (US2)

**Cel**: `new-app.yml -l <nazwa>` robi całość i można je bezpiecznie powtórzyć.

**Test niezależny**: `ansible/tests/offline.sh` z atrapami API.

- [X] T007 [US2] Preflight w `ansible/new-app.yml` i `ansible/roles/new_app/tasks/preflight.yml`; reguły nazw i rozpoznawania z `data-model.md`; pole w `ansible/secrets.example.yml`
- [X] T008 [US2] Repo z szablonu i rekord DNS w `ansible/roles/new_app/tasks/github.yml` i `dns.yml`
- [X] T009 [US2] Klucz deploy, aplikacja, baza, `DATABASE_URL` i webhook w `ansible/roles/new_app/tasks/coolify.yml` i `webhook.yml`
- [X] T010 [US2] Pierwszy deploy i sprawdzenie publicznego adresu w `ansible/roles/new_app/tasks/deploy.yml`
- [ ] T011 [US2] Przypadki na atrapach GitHuba, Cloudflare i Coolify w `ansible/tests/`: nowa apka, drugi przebieg bez zmian, wznowienie, odmowy, brak sekretów w wyjściu

## Phase 3: `app-demo` na szablonie (US4)

**Cel**: `https://demo-app.example.com` działa na szablonie.

**Test niezależny**: kroki 2-8 z `quickstart.md`.

- [X] T012 [US4] Operator: token Cloudflare w `ansible/secrets.yml`
- [ ] T013 [US4] Zmiana nazwy i archiwizacja starego `app-demo`; operator usuwa starą aplikację w Coolify
- [ ] T014 [US4] `new-app.yml -l demo` i weryfikacja według `specs/9-app-template/quickstart.md`, z pomiarem pamięci przy budowaniu

## Phase 4: Dokumentacja i przegląd

- [ ] T015 `SETUP.md`: odtworzenie całości od zera w jednym miejscu (kolejność, skrypty, kroki ręczne, uprawnienia i terminy tokenów); `ansible/NOTES.md`, `NOTES.md` i wyniki weryfikacji w `specs/9-app-template/quickstart.md`
- [ ] T016 Przegląd kodu i bezpieczeństwa, poprawki

## Zależności

- T001 -> T002 -> T003 -> T004 -> T006; T005 równolegle z T001-T004, przed T006.
- T007 -> T008 -> T009 -> T010 -> T011 (wspólna rola, więc po kolei).
- T014 wymaga T006, T011, T012 i T013. T013 dopiero, gdy T006, T011 i T012 są gotowe, żeby przerwa była krótka.

## Strategia

MVP: faza 1 i 2. Faza 3 dowodzi całości na prawdziwym serwerze.
