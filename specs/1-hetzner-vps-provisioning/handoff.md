# Handoff: 1-hetzner-vps-provisioning, 2026-08-03

## What was done

Pełny cykl `/ai-sdlc:work` dla issue #1 ukończony, PR otwarty:
[https://github.com/rootsher/ops-stack/pull/6](https://github.com/rootsher/ops-stack/pull/6)
(`Closes #1`).

- Spec/plan/tasks napisane, plan zatwierdzony w czacie (`approve(plan)`, commit `0ba97c2`).
- Wszystkie 20 zadań z `tasks.md` zaimplementowane i zweryfikowane (commity `f374148`,
  `3105a83`, `93de9db`, `cab430d`, `587350f`):
  - `terraform/modules/app-vps/` - `hcloud_firewall.this` + `hcloud_server.this`
    (`firewall_ids` łączy je), zmienne `app_name`/`server_type`/`location`/
    `ssh_allowed_ips`, outputy `vps_ip`/`vps_id`.
  - Root `terraform/` - `provider "hcloud"`, `module "app"` z `for_each = var.apps`, output
    `apps` -> `{ip, id}` per apka, `terraform.tfvars.example` z dwoma przykładowymi apkami.
- `code-reviewer` znalazł i zweryfikował realny bug: `apply_to` na `hcloud_firewall`
  odwołujący się do id serwera tworzył serwer *przed* firewallem (realne okno bez ochrony,
  mimo tego samego `apply`) - naprawione przez `firewall_ids` na `hcloud_server` (commit
  `147bdc6`), potwierdzone `terraform graph`. Dokumentacja (`research.md`, `data-model.md`)
  poprawiona do zgodności z faktycznym mechanizmem (commit `dd0a671`).
- Dodano `terraform/NOTES.md` opisujący tę pułapkę dla przyszłych sesji (commit `598c98a`).
- Terraform CLI v1.17.3 zainstalowany lokalnie (`~/.local/bin/terraform`) - nie było go w
  środowisku, a bez niego nie dałoby się uruchomić żadnej realnej weryfikacji.
- Historia commitów uznana za czystą/czytelną - bez squashowania przed PR.
- `status.yaml`: `stage: handed-off`.

## Decisions made this session

- Patrz `research.md` (sekcje 1-6, w tym poprawiona sekcja 2) i Assumptions w `spec.md`  - 
  wszystkie nietrywialne decyzje (provider, model firewalla, brak defaultu dla
  `ssh_allowed_ips`, region/typ domyślny, lokalny state, granulacja modułu) są tam opisane
  z uzasadnieniem.
- Jedna decyzja podjęta *w trakcie* implementacji, poza oryginalnym planem: mechanizm
  przypięcia firewalla zmieniony z `apply_to` na `firewall_ids` po tym, jak code review
  wykrył realne okno czasowe bez ochrony - opisana wyżej i w `research.md` sekcja 2.

## Gate state

`status.yaml`: `approvals.plan: approved`, `stage: handed-off` - to nie znaczy "PR scalony",
tylko że ta część pracy (plugin) jest zakończona; kontrola przeszła do PR. Druga/ostatnia
bramka w tym procesie to sam PR, oceniany przez operatora w realnym diffie, nie kolejne pytanie
w czacie.

## What did not work or is blocked

Nic nie jest zablokowane. Jedyny krok celowo pozostawiony operatorowi: manualny
`terraform apply`/`destroy` na realnym koncie Hetzner (wymaga realnego tokena i świadomej
decyzji o koszcie VPS) - opisany krok po kroku w `quickstart.md`, zaznaczony jako
niewykonany punkt w test planie PR.

## Next step

Operator przegląda PR #6 i decyduje: scalić, poprosić o zmiany, albo samodzielnie
wykonać manualną weryfikację end-to-end z `quickstart.md` na realnym koncie Hetzner przed
scaleniem. Po scaleniu: issue #3 (Ansible, baseline agentów na VPS) staje się odblokowane.
