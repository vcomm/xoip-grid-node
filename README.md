# XOIP Media Grid — Node Setup Guide

Run your own sovereign WebRTC SFU relay node on a Raspberry Pi, home server behind NAT, or cloud VPS in under two minutes.

## Quick Start (One-Line Install)

```bash
curl -fsSL https://raw.githubusercontent.com/vcomm/xoip-grid-node/main/install.sh | bash
```

The installer will:
1. Detect your CPU architecture (`amd64` or `arm64`).
2. Pull the pre-built multi-arch image (`ghcr.io/vcomm/xoip-sfu:latest`).
3. Ask for your **node profile** (`edge` or `full`), **display name**, and **region** (`EU`, `NA`, `AS`, `SA`, `AF`, `OC`).
4. Auto-detect your public WAN IP and local LAN IP.
5. Start the node via Docker Compose, verify `/health`, and print your node's Nostr identity (`npub`).

---

## Node Profiles

- **`edge`** *(Recommended for Raspberry Pi / 2 vCPU / 2 GB RAM)* — Lightweight stateless mode (in-memory, no database).
- **`full`** *(Recommended for permanent servers / 4+ GB RAM)* — Full QoS analytics with MongoDB persistence.

### Non-Interactive Install Examples

```bash
# Edge node with automatic dynamic IP refresh every 5 minutes
curl -fsSL https://raw.githubusercontent.com/vcomm/xoip-grid-node/main/install.sh | \
  bash -s -- -p edge -n "pi-edge-eu" -g EU --dynamic-ip-cron -y

# Full analytics node (with MongoDB)
curl -fsSL https://raw.githubusercontent.com/vcomm/xoip-grid-node/main/install.sh | \
  bash -s -- -p full -n "home-server" -g EU --dynamic-ip-cron -y
```

---

## Router / Firewall Port Forwarding

If your node is behind a home router (NAT), forward these ports to the machine's local LAN IP:

| Protocol | Port(s) | Purpose |
| :--- | :--- | :--- |
| **TCP** | `3010` | SFU HTTPS/HTTP API & Admin UI |
| **UDP** | `40000–40100` | Mediasoup WebRTC RTP media |

*(In `full` mode, MongoDB port `27017` is bound to `127.0.0.1` only and must not be exposed publicly.)*

---

## Verify Your Node

Once started, your node announces itself to public Nostr relays (`Kind 30078`) every 30 seconds:
- Local status: `curl -k https://localhost:3010/api/grid/status`
- Live network view: open `grid-monitor.html` — your node will appear automatically within ~30 seconds.

---

## Offline / Registry-Free Bundle (Optional)

If you want to distribute or install without `ghcr.io`:
1. Build local `.tar.gz` image bundles on a maintainer machine:
   ```bash
   ./build-images.sh --arch all
   ```
2. Run `./install.sh` from the `deploy/` directory (or pass `--base-url <HTTP_URL>` to download `xoip-sfu-<arch>.tar.gz`).
