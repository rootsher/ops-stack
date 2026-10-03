# Quickstart: uruchomienie i weryfikacja

## Przygotowanie (operator, jednorazowo)

1. Cloudflare -> My Profile -> API Tokens -> Create Token -> `Zone > DNS > Edit`, tylko strefa `example.com`.
2. W `ansible/`: `uv run ansible-vault edit secrets.yml`, dodać `cloudflare_api_token`.
3. Token Coolify musi mieć `read`, `write` i `deploy`.

## Nowa apka

```bash
# 1. dodać apkę w terraform/terraform.tfvars, potem terraform apply
cd ansible
export ANSIBLE_VAULT_PASSWORD_FILE=~/.config/ops-stack/vault-pass
uv run ansible-playbook baseline.yml -l <nazwa>
uv run ansible-playbook new-app.yml -l <nazwa>
```

## Weryfikacja

1. `./tests/offline.sh` przechodzi.
2. `https://<nazwa>-app.example.com/api/ready` zwraca 200; strona główna się otwiera.
3. Drugi przebieg `new-app.yml`: `changed=0`.
4. Push do `main` apki: nowa wersja pod adresem w ciągu 10 minut, odpytywanie co sekundę bez błędów.
5. Push z celowo błędną migracją: deploy nieudany, poprzednia wersja odpowiada. Potem cofnąć commit.
6. Zatrzymać bazę w Coolify: `/api/health` 200, `/api/ready` 503. Uruchomić bazę: `/api/ready` znów 200.
7. Zmienić wspólne CI i ponowić przebieg w apce bez commita w jej repo: działa nowa wersja.
8. Port 5432 na IP serwera jest zamknięty z internetu.
9. `-l nieznana`, brak `-l` i zły token kończą się błędem bez zmian.
