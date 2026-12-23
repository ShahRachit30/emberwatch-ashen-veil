# Online Deployment Guide — Emberwatch: Ashen Veil

Deploy the Godot **4.8** authoritative server for **Desktop (ENet)**, **Android (ENet/WebSocket)**, and **Web (`wss://`)** play with persistent character saves and automatic TLS.

---

## 1. Server Requirements & Capacity Estimate

From the 16-client, 10-simulated-minute mixed-zone & co-op Rift soak test (`docs/PERF.md`):
- **CPU**: `26.64 ms` average tick @ 20 Hz (`50 ms` budget) with 16 active players (`< 55%` of one core).
- **Network**: `16.05 KB/s` outbound delta per client (`~257 KB/s` = `~2.1 Mbps` peak aggregate for 16 players).
- **RAM**: `< 300 MB` steady-state RSS for Godot headless + 16 connected clients.
- **Recommended VPS**: **1–2 vCPU / 1–2 GB RAM** (e.g. \$5–\$12/mo Hetzner CX22, DigitalOcean Basic, Vultr, or AWS Lightsail) comfortably runs a full 16-player co-op server.

---

## 2. DNS, Firewall & TLS Certificate Setup

1. **DNS Record**: Point an **A** (and optional **AAAA**) record such as `play.example.com` -> your VPS public IPv4. Wait for propagation (`dig +short play.example.com`).
2. **Firewall (`ufw`)**:
   ```bash
   sudo ufw allow 22/tcp       # SSH
   sudo ufw allow 80/tcp       # HTTP (Let's Encrypt ACME + redirect)
   sudo ufw allow 443/tcp      # HTTPS + wss:// WebSockets via Caddy
   sudo ufw allow 7777/udp     # ENet UDP for Desktop / Android clients (only if hosting ENet)
   sudo ufw enable
   ```
   Keep `8080/tcp` (`/healthz`) bound to localhost (`127.0.0.1:8080`) or behind Caddy so internal status stays controlled.
3. **TLS Certificate**: `deploy/Caddyfile` uses Caddy 2 automatic Let's Encrypt provisioning when `play.example.com` resolves to the VPS and ports `80`/`443` are open. Replace `play.example.com` in `deploy/Caddyfile` with your domain.

---

## 3. Running with Docker Compose (Recommended)

1. Install Docker Engine & Docker Compose plugin on the VPS.
2. Clone the repository:
   ```bash
   git clone https://github.com/ShahRachit30/emberwatch-ashen-veil.git
   cd emberwatch-ashen-veil
   ```
3. Configure transport in `docker-compose.yml` or `.env` (never committed):
   - **Web + `wss://` server**: keep `USE_WEBSOCKET=1`, expose Caddy (`80`/`443`), and optionally build the Web client export into `./build/web`.
   - **Desktop / Android ENet server**: set `USE_WEBSOCKET=0` so port `7777/udp` runs ENet.
4. Build and start:
   ```bash
   docker compose up -d --build
   docker compose logs -f emberwatch-server
   ```
5. Verify health locally on the VPS:
   ```bash
   curl -fsS http://127.0.0.1:8080/healthz
   # {"max_players":16,"players":0,"protocol_version":2,"status":"ok","uptime_sec":12}
   ```

---

## 4. Updating Without Losing Character Data

Character files live in the named Docker volume `emberwatch_characters` mounted at `/data/characters`. Rebuilding the container image never deletes named volumes:

```bash
cd emberwatch-ashen-veil
git pull --ff-only
docker compose build --pull emberwatch-server
docker compose up -d --no-deps emberwatch-server
```
On container stop (`SIGTERM` / shutdown), `NetSession` flushes all connected players' character files before exit.

---

## 5. Backing Up & Restoring Character Saves

- **Backup**:
  ```bash
  docker run --rm \
    -v emberwatch-ashen-veil_emberwatch_characters:/data:ro \
    -v "$(pwd)":/backup \
    alpine tar -czf /backup/chars-$(date +%F).tar.gz -C /data .
  ```
- **Restore** (stop server first so live state isn't flushed over restored files):
  ```bash
  docker compose stop emberwatch-server
  docker run --rm \
    -v emberwatch-ashen-veil_emberwatch_characters:/data \
    -v "$(pwd)":/backup \
    alpine sh -c "rm -rf /data/* && tar -xzf /backup/chars-YYYY-MM-DD.tar.gz -C /data"
  docker compose start emberwatch-server
  ```

---

## 6. Connecting Clients

- **Desktop / Android (ENet, when `USE_WEBSOCKET=0`)**: Select **ENet**, enter `play.example.com` (or IP) and port `7777`, click **Join Server**.
- **Desktop / Android (WebSocket behind Caddy, when `USE_WEBSOCKET=1`)**: Enable **WebSocket**, enter Server URL `wss://play.example.com/ws`, click **Join Server**.
- **Web Build (HTML5)**: Open `https://play.example.com`; the client defaults to WebSocket and connects via `wss://play.example.com/ws`.

---

## 7. Troubleshooting

| Client / Log Message | Cause & Fix |
| :--- | :--- |
| `Protocol version mismatch (server requires v2).` | Client and server are from different versions. Update client or server build so `ServerGuard.PROTOCOL_VERSION` matches. |
| `Cannot reach server at ...` | Firewall blocking `7777/udp` (ENet) or `443/tcp` (WSS), DNS mismatch, or server container stopped. Check `docker compose ps` and `ufw status`. |
| `Server is currently full.` | Active peers reached `MAX_CLIENTS`. Raise `MAX_CLIENTS` in `docker-compose.yml` or wait for a slot. |
| `Character identity check failed (secret token mismatch).` | Client `user://identity.json` token doesn't match the stored `player_id` hash on server. Restore backup identity or remove old `<player_id>.json` if resetting. |
| `Disconnected by server: rate limit exceeded.` | Client flooded RPCs past `data/balance/mmo_balance.json` `rate_limits`. Client waits and reconnects normally unless scripted. |
| `WebSocket upgrade failed` in Caddy | Ensure `USE_WEBSOCKET=1` on `emberwatch-server`, DNS points to the VPS, and ports `80`/`443` aren't blocked by cloud security groups. |
