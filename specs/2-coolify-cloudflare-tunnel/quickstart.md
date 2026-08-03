# Quickstart: uruchomienie i weryfikacja

Oczekiwane zachowanie endpointu: [contracts/public-endpoint.md](./contracts/public-endpoint.md).
Polecenia uruchamiać w katalogu `coolify/`, jeśli nie napisano inaczej.

## 0. Docker (operator, jednorazowo)

Przed instalacją zapisać stan do porównania:
`sudo firewall-cmd --list-all-zones > /tmp/fw-before.txt`.

```bash
sudo install -D -m 0644 host/daemon.json /etc/docker/daemon.json
sudo dnf install moby-engine docker-compose
sudo systemctl enable --now docker
```

Jeśli `/etc/docker/daemon.json` już istnieje, najpierw go porównać, a nie nadpisywać. Nie
dodawać użytkownika do grupy `docker`.

Oczekiwane: `sudo docker info` pokazuje `selinux` w Security Options; strefa `remote` bez
zmian; `systemctl is-active cloudflared` zwraca `active`; SSH przez tunel `pc` działa.

Cofnięcie: `sudo docker compose down`, `sudo systemctl disable --now docker.service docker.socket`,
`sudo dnf remove moby-engine docker-compose`, usunąć `/etc/docker/daemon.json`, restart
maszyny (usuwa interfejsy i reguły). `/var/lib/docker` zawiera dane Coolify; usuwać tylko
świadomie.

## 1. Test offline

`./tests/config.sh` ma zakończyć się sukcesem.

## 2. Coolify lokalnie

1. `./init-env.sh`, potem `sudo docker compose up -d`. Zapisać kopię `APP_KEY` poza tą maszyną.
2. `http://127.0.0.1:8000`: utworzyć konto administratora i włączyć 2FA.
3. `ss -ltn`: porty 8000, 6001 i 6002 tylko na `127.0.0.1`. Próba z innego urządzenia w sieci
   ma się nie udać.
4. `sudo docker compose down`, `sudo docker compose up -d`: konto nadal istnieje. Nie używać `down -v`,
   bo usuwa dane.
5. Utworzyć w Coolify aplikację z przykładowego repo z sekretem webhooka i uruchomić
   `./tests/webhook-signature.sh`: brak podpisu i zły podpis odrzucone, poprawny przyjęty.

## 3. Deploy na VPS (koszt, operator)

1. W `terraform/` dodać apkę testową z publicznym IP tej maszyny w `ssh_allowed_ips` i wykonać
   `terraform apply`. Jeśli brakuje polecenia `terraform`, najpierw je zainstalować.
2. Dodać klucz publiczny z Coolify do `authorized_keys` roota na VPS, dodać serwer w Coolify i
   przejść jego walidację.
3. Przenieść aplikację testową na ten serwer i wdrożyć ją ręcznie. Ma odpowiadać na porcie 80.
4. `sudo docker compose down` i przez co najmniej 5 minut odpytywać aplikację: 100% odpowiedzi.

## 4. End-to-end (wymaga domeny w Cloudflare)

1. `cloudflared tunnel login`, `tunnel create`, `tunnel route dns <tunel> <host>`; plik
   poświadczeń przenieść do `coolify/`, a `~/.cloudflared/cert.pem` usunąć.
2. Włączyć `compose.tunnel.yaml` zgodnie z `.env.example` i wykonać `sudo docker compose up -d`.
3. `https://<host>/` i `https://<host>/login` zwracają 404.
4. W GitHubie dodać webhook: adres z kontraktu, typ `application/json`, sekret z Coolify,
   tylko zdarzenie push.
5. Push: deploy tego commita rusza w ciągu 60 s.
6. Zatrzymać tunel i zrobić push: brak deployu, aplikacja działa. Po przywróceniu tunelu użyć
   "Redeliver" w ustawieniach webhooka: deploy rusza.

## 5. Sprzątanie

Usunąć webhook, aplikację i serwer testowy z Coolify, a VPS przez Terraform.
