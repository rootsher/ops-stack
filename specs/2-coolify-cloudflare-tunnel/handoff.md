# Handoff: 2-coolify-cloudflare-tunnel, 2026-08-03

## What was done

- PR otwarty: <https://github.com/rootsher/ops-stack/pull/8> (`Refs #2`, issue zostaje otwarte).
- `coolify/` gotowe i uruchomione na maszynie `ops-stack`. Zadania T001-T012, T017, T018 zrobione.
- Na żywo sprawdzone: start, trwałość danych po `down`/`up`, porty tylko na `127.0.0.1`,
  odrzucanie webhooków bez podpisu i z błędnym podpisem, przyjęcie poprawnego.
- Docker i reguła zapory zapisane też w repo `pc-config` (`docker/`).

## Decisions made this session

- Zwykły Docker przez `sudo`, bez grupy `docker`. Podman nie jest oficjalnie wspierany.
- Przez tunel tylko ścieżka webhooka; panel wyłącznie lokalnie.
- Kontenerom zablokowano `10.77.0.1` regułą w strefie firewalld `docker`, bo omijały strefę
  `remote` i dosięgały sshd.
- `Refs #2` zamiast `Closes #2`, dopóki nie przejdzie test z domeną.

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

- T015: spec (SC-004) wymaga 5 minut przerwy, próba trwała 82 s.
- Niepotwierdzone: czy reguła zapory na PC przetrwa restart.
- W projekcie Coolify `webhook-test` zostały dwie nieużywane aplikacje `coolify-examples`.

## Next step

Operator decyduje o T015 (powtórka albo akceptacja krótszej próby), potem merge PR #8.
