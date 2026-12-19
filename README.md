# Wizard-Blocks

a wizard, a mine and a dream.

Self-hosted solo mining for Bitcoin Cash (BCH) with a 16-bit pixel-art web UI.
Uses your own node. 100% of every block reward goes to you. No fees.
Current release: **0.1.4-alpha**

## Install
- Umbrel: [docs/INSTALL-UMBREL.md](docs/INSTALL-UMBREL.md)
- Umbrel, Bitcoin (simple stats page, pruned node OK): [docs/INSTALL-UMBREL-BTC.md](docs/INSTALL-UMBREL-BTC.md)
- Testnets: [BCH](deploy/bch-testnet/README.md) · [BTC](deploy/btc-testnet/README.md)

## Connect a miner
| setting | value |
|---|---|
| URL | `stratum+tcp://umbrel.local:62023` |
| user | any name, e.g. `bitaxe1` |
| password | `x` (or `d=1024` to set your difficulty) |

Every miner gets a 16-bit character in The Mine, named after its user. Pick a race with `race=` in the password, e.g. `x,race=elf` or `d=1024,race=dwarf`: human, elf, dwarf, darkelf, halfling, halforc, gnome. No race = random (always the same for that miner).

### Optional TLS (`stratum+ssl://`)
Plain TCP (`listen` / `WB_STRATUM_LISTEN`) keeps working normally. To also accept encrypted Stratum connections (`stratum+ssl://`), set all three options together (in config JSON under `"stratum"` or as environment variables):

| config JSON | env var | example |
|---|---|---|
| `listen_tls` | `WB_LISTEN_TLS` | `0.0.0.0:62024` |
| `tls_cert` | `WB_TLS_CERT` | `/certs/fullchain.pem` |
| `tls_key` | `WB_TLS_KEY` | `/certs/privkey.pem` |

If only one or two of these are set, startup stops with a clear error message.
- **Let's Encrypt:** mount or point `tls_cert` to `fullchain.pem` and `tls_key` to `privkey.pem`.
- **Self-signed cert (LAN/testing):** generate one with `openssl req -x509 -newkey rsa:2048 -nodes -keyout key.pem -out cert.pem -days 365 -subj "/CN=wizard-blocks"` and point `tls_cert`/`tls_key` to those files.

## Web UI
- **The Mine:** a wizard digging a pixel-art mine with live hashrate, shares and luck.
- **The Ledger:** full stats plus Settings (payout, difficulty; optional settings password).

## Docs
[How it works](docs/DESIGN.md) · [Tests and results](docs/TESTING.md)
