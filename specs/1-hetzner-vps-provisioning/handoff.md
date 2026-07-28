# Handoff: 1-hetzner-vps-provisioning, 2026-08-03

## What was done

- Spec (`spec.md`), plan (`plan.md`, `research.md`, `data-model.md`,
  `contracts/module-interface.md`, `quickstart.md`) i tasks (`tasks.md`) napisane i
  zacommitowane (commity `b6fdb52`, `622b519`, `b61f2cd`, `e635ced`).
- Plan zatwierdzony przez operatora w czacie - `approve(plan)` (commit `0ba97c2`).
- Faza Setup (T001-T003): `terraform/.gitignore`, `terraform/versions.tf`,
  `terraform/modules/app-vps/versions.tf` - commit `f374148`.
- User Story 1 (T004-T011, "postawienie VPS dla nowej apki jedną zmianą konfiguracji")  - 
  w pełni zaimplementowana i zweryfikowana, commit `3105a83`:
  - Moduł `terraform/modules/app-vps/` (`variables.tf`, `main.tf` - `hcloud_server.this`,
    `outputs.tf` - `vps_ip`/`vps_id`).
  - Root `terraform/` (`variables.tf` - `hcloud_token` + `apps` map, `main.tf` - provider
    `hcloud` + `module "app"` z `for_each = var.apps`, `outputs.tf` - mapa `apps` -> `{ip,
    id}`).
  - `terraform/terraform.tfvars.example` z jednym przykładowym wpisem ("demo").
  - Zweryfikowane lokalnie (bez realnych zasobów): `terraform fmt -check`, `terraform
    init -backend=false`, `terraform validate`, `terraform plan` - plan pokazuje
    dokładnie jeden `hcloud_server` do utworzenia, zero błędów.
- Terraform CLI v1.17.3 zainstalowany lokalnie w `~/.local/bin/terraform` (nie było go w
  środowisku), żeby w ogóle dało się uruchomić powyższą weryfikację.

## Decisions made this session

- Firewall jeszcze nie istnieje po User Story 1 - to świadomy, przejściowy stan tylko do
  celów weryfikacji przez `terraform plan` (nie do realnego `apply`); User Story 2 (dalej
  w `tasks.md`) dodaje `hcloud_firewall` w tym samym module, zanim cokolwiek trafi na
  realne konto Hetzner. Patrz `tasks.md`, sekcja "Implementation Strategy".
- `coalesce(each.value.server_type, "cx22")` / `coalesce(each.value.location, "fsn1")` w
  root `main.tf` - bo `server_type`/`location` w mapie `var.apps` są `optional()` i mogą
  być `null`; `coalesce` odtwarza defaulty modułu zamiast przepuszczać jawny `null`.
- Resource modułu nazwany jawnie `hcloud_server.this` (ustalone w opisie zadania T005), a
  nie zostawione do swobodnego wyboru - żeby T006 (outputs) mogło bezpiecznie odwołać się
  do jego atrybutów bez znajomości treści T005 w locie.
- `image = "ubuntu-24.04"` zahardkodowane w zasobie `hcloud_server.this` - wybór systemu
  operacyjnego jest poza zakresem tego issue (konfiguracja oprogramowania VPS to osobny
  etap, Ansible/issue #3); nie ma to własnej zmiennej.

## Gate state

`status.yaml`: `approvals.plan: approved` (zatwierdzone w czacie przez operatora po
wyświetleniu pełnej treści `plan.md`, `plan_approved_by: 4412263+rootsher@users.noreply.github.com`,
`plan_approved_at: 2026-08-03`). `stage: implementing`. Jedna bramka w całym procesie - bez
niej nie przeszlibyśmy do `/speckit-tasks`/implementacji; wynik końcowy będzie oceniany w
PR, nie przez drugą bramkę w czacie.

## What did not work or is blocked

Nic nie jest zablokowane. Jedyna rzecz odłożona celowo: realny `terraform apply` na
prawdziwym koncie Hetzner (manualna weryfikacja end-to-end z `quickstart.md`) wymaga
tokena API operatora i świadomej decyzji o poniesieniu kosztu - to krok operatora, nie coś
wykonywane automatycznie w tej sesji.

## Next step

Zaimplementować User Story 2 (T012-T016, firewall: `ssh_allowed_ips` z walidacją odrzucającą
pustą listę, zasób `hcloud_firewall` przypięty przez `apply_to` do `hcloud_server.this`,
reguły 22/80/443) - zgodnie z `tasks.md`. Po niej User Story 3 (T017-T018) i Polish
(T019-T020), review (`code-reviewer`), ewentualny squash historii, i PR z `Closes #1`.
