# Tasks: Coolify lokalnie w ops-stack + publiczny endpoint na webhooki z GitHub

**Input**: dokumenty z `/specs/2-coolify-cloudflare-tunnel/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/public-endpoint.md

Oznaczenia: `[P]` = można równolegle (inne pliki, brak zależności), `[USn]` = historia ze spec.md.
**(operator)** = wymaga sudo, kosztu albo konta zewnętrznego, więc wykonuje to operator.

## Phase 1: Setup

- [X] T001 [P] Utworzyć `coolify/.gitignore` (`.env`, poświadczenia tunelu `*.json` z wyjątkiem `host/daemon.json`) i `coolify/.env.example` z nazwami zmiennych bez wartości
- [X] T002 [P] Utworzyć `coolify/host/daemon.json`: domyślna publikacja na 127.0.0.1, limit logów (SELinux włącza usługa z Fedory)

## Phase 2: Foundational

- [X] T003 Utworzyć `coolify/init-env.sh`: losuje sekrety z data-model.md do `coolify/.env` z prawami 0600, odmawia nadpisania istniejącego pliku

## Phase 3: US1 - Coolify na własnej maszynie (P1)

**Cel**: panel działa lokalnie, dane przetrwają restart, nic nie wychodzi poza 127.0.0.1.
**Test niezależny**: quickstart.md, sekcje 1 i 2, kroki 1-4.

- [X] T004 [US1] Utworzyć test offline `coolify/tests/config.sh`: publikowane porty tylko na 127.0.0.1, brak gniazda Dockera i trybu uprzywilejowanego, obrazy przypięte digestem, brak sekretu przerywa start, sekrety ignorowane przez Git
- [X] T005 [US1] Utworzyć `coolify/compose.yaml`: Coolify 4.7.10, Postgres, Redis, nazwane wolumeny, `AUTOUPDATE=false`, zmienne wymagane przez `${X:?}`
- [X] T006 [US1] **(operator)** Zainstalować Dockera według quickstart.md sekcja 0 i potwierdzić SELinux, firewalld i tunel `pc`
- [X] T007 [US1] **(operator)** Uruchomić Coolify z `coolify/compose.yaml` i przejść quickstart.md sekcja 2, kroki 1-4

## Phase 4: US3 - Fałszywe webhooki są odrzucane (P1)

**Cel**: deploy wyzwala tylko żądanie z poprawnym podpisem; z internetu widać jedną ścieżkę.
**Test niezależny**: `coolify/tests/webhook-signature.sh` na adresie lokalnym, bez domeny i VPS.

- [X] T008 [US3] Dodać do `coolify/tests/config.sh` sprawdzenie tras według contracts/public-endpoint.md przez `cloudflared tunnel ingress validate` i `ingress rule`
- [X] T009 [P] [US3] Utworzyć `coolify/cloudflared.yml`: dokładna ścieżka webhooka do Coolify, reszta 404
- [X] T010 [P] [US3] Utworzyć `coolify/tests/webhook-signature.sh`: brak podpisu, zły i poprawny podpis; ocena po treści odpowiedzi; sekret nie trafia do argumentów procesu
- [X] T011 [US3] **(operator)** Utworzyć aplikację testową w Coolify i uruchomić `coolify/tests/webhook-signature.sh` (quickstart.md sekcja 2, krok 6)

## Phase 5: US2 - Push do GitHuba wyzwala deploy (P1)

**Cel**: push rusza deploy przez publiczny adres.
**Test niezależny**: quickstart.md sekcja 4, kroki 1-5.

- [X] T012 [US2] Utworzyć `coolify/compose.tunnel.yaml`: `cloudflared` przypięty digestem, bez portów, konfiguracja i poświadczenia tylko do odczytu; włączany przez `COMPOSE_FILE` w `.env`
- [X] T013 [US2] **(operator, VPS)** Postawić VPS testowy i wdrożyć na nim aplikację (quickstart.md sekcja 3, kroki 1-5)
- [X] T014 [US2] **(operator, domena)** Utworzyć tunel, rekord DNS i webhook, sprawdzić deploy po pushu (quickstart.md sekcja 4, kroki 1-5)

## Phase 6: US4 - Wyłączenie ops-stack nie rusza apek (P2)

**Cel**: aplikacja działa bez Coolify i tunelu; nowe deploye czekają.
**Test niezależny**: quickstart.md sekcja 3, krok 6 oraz sekcja 4, krok 6.

- [X] T015 [US4] **(operator, VPS)** Zatrzymać Coolify i przez 5 minut odpytywać aplikację (quickstart.md sekcja 3, krok 6). Próba trwała 82 s zamiast 5 minut; operator uznał ją za wystarczającą (2026-08-03)
- [X] T016 [US4] **(operator, domena)** Zatrzymać tunel, zrobić push, przywrócić tunel i ponowić webhook (quickstart.md sekcja 4, krok 6)

## Phase 7: Polish

- [X] T017 [P] Utworzyć `coolify/NOTES.md`: opis katalogu, pułapki, czego nie robić
- [X] T018 [P] Zaktualizować `NOTES.md` w korzeniu repo: decyzje o Coolify i bieżący status

## Dependencies

- T001-T003 -> T005 -> T006 -> T007 -> T011. T004 powstaje przed T005, T008 przed T009.
- T012 wymaga T005 i T009. T013 wymaga T007. T014 wymaga T011, T012, T013 i domeny.
- T015 wymaga T013. T016 wymaga T014.
- Równolegle: T001+T002; T009+T010; T017+T018.

## Implementation Strategy

1. Najpierw wszystkie pliki i test offline: T001-T005, T008-T010, T012, T017, T018.
2. Potem US1 i US3 na żywo: T006, T007, T011 (MVP, warunek otwarcia PR).
3. T013-T016 po udostępnieniu VPS i domeny.
