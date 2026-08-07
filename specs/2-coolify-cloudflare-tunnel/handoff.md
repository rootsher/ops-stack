# Handoff: 2-coolify-cloudflare-tunnel, 2026-08-03

## What was done

- PR otwarty: <https://github.com/rootsher/ops-stack/pull/8> (`Closes #2`).
- `coolify/` gotowe i uruchomione na maszynie `ops-stack`. Zadania T001-T012, T017, T018 zrobione.
- Na żywo sprawdzone: start, trwałość danych po `down`/`up`, porty tylko na `127.0.0.1`,
  odrzucanie webhooków bez podpisu i z błędnym podpisem, przyjęcie poprawnego.
- Docker i reguła zapory zapisane też w repo `pc-config` (`docker/`).

## Decisions made this session

- Zwykły Docker przez `sudo`, bez grupy `docker`. Podman nie jest oficjalnie wspierany.
- Przez tunel tylko ścieżka webhooka; panel wyłącznie lokalnie.
- Kontenerom zablokowano `10.77.0.1` regułą w strefie firewalld `docker`, bo omijały strefę
  `remote` i dosięgały sshd.

## Gate state

`approvals.plan: approved`, `stage: handed-off`. Implementację ocenia operator w PR.

## Update: VPS i domena

- VPS `demo` odtworzony przez Terraform z kluczem Coolify; Coolify podłączył go bez ręcznych
  kroków na serwerze. Zapora: 80/443 tylko z Cloudflare, SSH tylko z adresu maszyny `ops-stack`.
- `https://demo-app.example.com` odpowiada 200 przez proxy Cloudflare (tryb Full strict).
  Konwencja: `<nazwa>-app.example.com`.
- Tunel `ops-stack-webhooks` i rekord `hooks.example.com` istnieją, poświadczenia w
  `coolify/tunnel-credentials.json`. Rekordy DNS i tryb SSL ustawiono w panelu, nie w kodzie.

- Tunel działa. Publicznie odpowiada tylko ścieżka webhooka, `/` i `/login` dają 404.
- Prywatne repo `rootsher/app-demo` (deploy key tylko do odczytu, webhook z sekretem): push
  wdraża się sam, nowa wersja była na stronie po 45 s.
- Próba z wyłączonym Coolify i tunelem: 82 s, 15 z 15 odpowiedzi poprawnych. Push w tym czasie
  nie wdrożył się (webhook 530), a po ponowieniu webhooka wszedł po 41 s.
- Szablon apek i skrypt dodawania apki: issue #9.

## What did not work or is blocked

- T015: próba trwała 82 s zamiast 5 minut z SC-004; operator uznał ją za zaliczoną.
- Na VPS `demo` loguje się tylko Coolify; klucz operatora do dodania w issue #3.
- Po restarcie PC reguła zapory została, a Coolify i tunel wstały same (sprawdzone).
- W projekcie Coolify `webhook-test` zostały dwie nieużywane aplikacje `coolify-examples`.

## Next step

Operator scala PR #8 (zamyka issue #2). Potem issue #3.
