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

Przed `systemctl enable` sprawdzić plik razem z flagą z usługi Fedory:
`sudo dockerd --validate --selinux-enabled --config-file /etc/docker/daemon.json`.

Oczekiwane: `sudo docker version` pokazuje wersję 28 lub nowszą; `sudo docker info` pokazuje `selinux` w Security Options; strefa `remote` bez
zmian; `systemctl is-active cloudflared` zwraca `active`; SSH przez tunel `pc` działa.

Cofnięcie: `sudo docker compose down`, `sudo systemctl disable --now docker.service docker.socket`,
`sudo dnf remove moby-engine docker-compose`, usunąć `/etc/docker/daemon.json`, restart
maszyny (usuwa interfejsy i reguły). `/var/lib/docker` zawiera dane Coolify; usuwać tylko
świadomie.

## 1. Test offline

`./tests/config.sh` ma zakończyć się sukcesem.

## 2. Coolify lokalnie

1. `./init-env.sh`, potem `sudo chown root:root .env`, żeby programy z konta operatora nie
   mogły odczytać sekretów. Zapisać kopię `APP_KEY` poza tą maszyną (`sudo grep APP_KEY .env`).
2. `sudo docker compose config -q`, potem `sudo docker compose up -d`. Od razu otworzyć
   `http://coolify.localhost:8000`, utworzyć konto administratora i włączyć 2FA. Coolify
   przyjmuje pierwszą rejestrację tylko przez 10 minut od startu; po tym czasie
   `sudo docker compose restart coolify`. Nie używać adresu `127.0.0.1:8000` w przeglądarce:
   ciasteczka panelu trafiałyby do innych lokalnych aplikacji na tym adresie.
3. `ss -ltn`: porty 8000, 6001 i 6002 tylko na `127.0.0.1`. Próba z innego urządzenia w sieci
   ma się nie udać.
4. `sudo docker compose down`, `sudo docker compose up -d`: konto nadal istnieje. Nie używać `down -v`,
   bo usuwa dane.
5. Zablokować kontenerom dostęp do SSH tej maszyny. Reguły Dockera omijają strefę `remote`
   (potwierdzone 2026-08-03: bez tej reguły sshd odpowiadał kontenerowi):

   ```bash
   sudo firewall-cmd --zone=docker --add-rich-rule='rule family="ipv4" destination address="10.77.0.1" drop'
   sudo docker compose exec coolify sh -c 'curl -sS -m 5 http://10.77.0.1:22; echo "ssh rc=$?"; curl -sS -m 5 -o /dev/null https://github.com; echo "internet rc=$?"'
   ```

   Oczekiwane `ssh rc=28` i `internet rc=0`; `ssh rc=1` oznacza, że sshd odpowiedział. Potem
   powtórzyć pierwszą komendę z `--permanent`. Cofnięcie: `--remove-rich-rule` z tą samą regułą,
   bez `--permanent` i z nim.
6. `sudo docker compose restart coolify` i od razu utworzyć aplikację z przykładowego publicznego
   repo na serwerze `localhost` (później Coolify uzna go za niedostępny) albo zrobić ten krok po
   dodaniu VPS. Ustawić sekret webhooka i uruchomić `./tests/webhook-signature.sh`: brak podpisu
   i zły podpis odrzucone, poprawny przyjęty. Deploy na `localhost` ma się nie udać.

## 3. Deploy na VPS (koszt VPS, wymaga domeny w Cloudflare)

1. W Coolify (Keys & Tokens -> Private Keys) wygenerować parę ED25519 `coolify-app-servers` i
   wpisać jej klucz publiczny jako `coolify_ssh_public_key` w `terraform/terraform.tfvars`.
2. Tam też dodać apkę z publicznym IP tej maszyny w `ssh_allowed_ips` i wykonać
   `terraform apply`. Serwer istniejący przed tą zmianą nie dostanie klucza sam: dopisać go do
   `authorized_keys` roota albo odtworzyć serwer.
3. W Cloudflare dodać rekord A `<nazwa>-app.<domena>` na IP serwera z włączonym proxy i ustawić
   tryb SSL/TLS "Full (strict)".
4. Dodać serwer w Coolify z kluczem `coolify-app-servers` i przejść walidację (instaluje Dockera).
5. Utworzyć aplikację na tym serwerze z domeną `https://<nazwa>-app.<domena>` i wdrożyć ją. Ma
   odpowiadać pod tym adresem; wejście wprost na IP serwera ma się nie udać.
6. `sudo docker compose stop` i przez co najmniej 5 minut odpytywać ten adres: 100% odpowiedzi.
   Potem `sudo docker compose start`.

## 4. End-to-end (wymaga domeny w Cloudflare)

1. `cloudflared tunnel login`, `tunnel create`, `tunnel route dns <tunel> <host>`; potem
   `mv ~/.cloudflared/<UUID>.json ./tunnel-credentials.json`, `chmod 600 tunnel-credentials.json`
   i usunąć `~/.cloudflared/cert.pem`.
2. W `.env` (przez `sudo`) ustawić `COMPOSE_FILE=compose.yaml:compose.tunnel.yaml` i `TUNNEL_ID`.
   Wykonać `test -f tunnel-credentials.json && sudo docker compose up -d`; bez tego pliku Docker
   utworzyłby w jego miejscu katalog.
3. `https://<host>/` i `https://<host>/login` zwracają 404.
4. W GitHubie dodać webhook: adres z kontraktu, typ `application/json`, sekret z Coolify,
   tylko zdarzenie push.
5. Push: deploy tego commita rusza w ciągu 60 s.
6. Zatrzymać tunel i zrobić push: brak deployu, aplikacja działa. Po przywróceniu tunelu użyć
   "Redeliver" w ustawieniach webhooka: deploy rusza.

## 5. Sprzątanie

Usunąć webhook, aplikację i serwer testowy z Coolify, a VPS przez Terraform.
