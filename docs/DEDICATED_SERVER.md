# Dedicated Server Guide — Emberwatch: Ashen Veil

The repository ships a headless dedicated-server mode built directly into the main entry point (`scenes/main.gd`), avoiding duplicate RPC node-path setup while loading zero GUI/viewport nodes.

## Command-Line Flags

Pass game flags after `--` (or directly in an exported server build):

| Flag | Default | Description |
| :--- | :--- | :--- |
| `--server` | off | Starts headless authoritative server mode (no window/UI). |
| `--port=<N>` | `7777` | UDP (ENet) or TCP (WebSocket) listen port (`1024`–`65535`). |
| `--no-ai-allies` | allies on | Disables roaming AI companion heroes. |
| `--ws` / `--websocket` | ENet | Hosts via `WebSocketMultiplayerPeer` for browser (`HTML5`) or relay clients. |

## Examples

### 1. Desktop & Android LAN / Internet Server (ENet UDP)
```bash
godot --headless --path . -- --server --port=7777
```
Clients on Desktop or Android select **ENet (default)**, enter the host LAN/WAN IP and port `7777`, and click **Join Server**.

### 2. Web Client Server (WebSocket)
```bash
godot --headless --path . -- --server --port=7777 --ws
```
- Local testing: connect using Server URL `ws://127.0.0.1:7777`.
- Production HTTPS web hosting: terminate TLS in front of port `7777` with Nginx/Caddy and connect clients using `wss://your-domain.example/ws`.

## Firewall & Ports
- **ENet mode**: allow inbound **UDP** on `7777` (or your chosen `--port`).
- **WebSocket mode**: allow inbound **TCP** on `7777` (or `443` via reverse proxy).
- Rate limits, payload validation caps, and violation kick thresholds are configurable in `data/balance/mmo_balance.json`.
