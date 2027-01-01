#!/usr/bin/env bash
# Stand up BCHN regtest, point Wizard-Blocks at it, mine blocks through
# Stratum, and write proof files under testnet/runtime/proof/.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
RUNTIME=${WB_REGTEST_RUNTIME:-$ROOT/testnet/runtime}
CACHE=${WB_REGTEST_CACHE:-$ROOT/testnet/.cache}
PROOF=$RUNTIME/proof
BCHN_VER=29.2.0
BCHN_TGZ=bitcoin-cash-node-${BCHN_VER}-x86_64-linux-gnu.tar.gz
BCHN_SHA256=23bbe9ff749136a9b832a2a59023ce76a5391322c1ea2f4f24b5b91f035081bc
BCHN_URL=https://download.bitcoincashnode.org/releases/${BCHN_VER}/linux/${BCHN_TGZ}
MIN_POOL_BLOCKS=${MIN_POOL_BLOCKS:-8}

need() { command -v "$1" >/dev/null || { echo "missing $1" >&2; exit 1; }; }
need go; need curl; need python3; need tar; need sha256sum

mkdir -p "$RUNTIME" "$CACHE" "$PROOF" "$RUNTIME/logs" "$RUNTIME/engine" "$RUNTIME/node-a" "$RUNTIME/node-b"

if [[ ! -x $RUNTIME/bchn/bin/bitcoind ]]; then
  if [[ ! -f $CACHE/$BCHN_TGZ ]]; then
    echo "downloading Bitcoin Cash Node $BCHN_VER"
    curl -fsSL -o "$CACHE/$BCHN_TGZ" "$BCHN_URL"
  fi
  echo "$BCHN_SHA256  $CACHE/$BCHN_TGZ" | sha256sum -c
  tar -xzf "$CACHE/$BCHN_TGZ" -C "$CACHE"
  rm -rf "$RUNTIME/bchn"
  mv "$CACHE/bitcoin-cash-node-${BCHN_VER}" "$RUNTIME/bchn"
fi
export PATH="$RUNTIME/bchn/bin:$PATH"

echo "building wizard-blocks and testminer"
( cd "$ROOT" && go build -o "$RUNTIME/wizard-blocks" ./cmd/wizard-blocks && go build -o "$RUNTIME/testminer" ./cmd/testminer )

if [[ ! -f $RUNTIME/rpc.pass ]]; then
  echo wbregtest > "$RUNTIME/rpc.user"
  head -c 24 /dev/urandom | base64 | tr -d '/+=' > "$RUNTIME/rpc.pass"
  chmod 600 "$RUNTIME/rpc.pass"
fi
RPC_USER=$(cat "$RUNTIME/rpc.user")
RPC_PASS=$(cat "$RUNTIME/rpc.pass")

cliA() { bitcoin-cli -regtest -datadir="$RUNTIME/node-a" -rpcuser="$RPC_USER" -rpcpassword="$RPC_PASS" -rpcport=18443 "$@"; }
cliB() { bitcoin-cli -regtest -datadir="$RUNTIME/node-b" -rpcuser="$RPC_USER" -rpcpassword="$RPC_PASS" -rpcport=18453 "$@"; }

stop_old() {
  if [[ -f $RUNTIME/pids ]]; then
    while read -r pid; do kill "$pid" 2>/dev/null || true; done < "$RUNTIME/pids"
  fi
  cliA stop >/dev/null 2>&1 || true
  cliB stop >/dev/null 2>&1 || true
  sleep 1
}
stop_old
: > "$RUNTIME/pids"

# Fresh chain every run so heights in the proof are unambiguous.
rm -rf "$RUNTIME/node-a" "$RUNTIME/node-b" "$RUNTIME/engine"
mkdir -p "$RUNTIME/node-a" "$RUNTIME/node-b" "$RUNTIME/engine"

# Node A is the mining node. It also binds P2P port+1, so node B uses 18555.
bitcoind -regtest -datadir="$RUNTIME/node-a" -daemon \
  -server=1 -rpcuser="$RPC_USER" -rpcpassword="$RPC_PASS" \
  -rpcbind=127.0.0.1 -rpcallowip=127.0.0.1 -rpcport=18443 \
  -bind=127.0.0.1:18444 -port=18444 -listen=1 \
  -zmqpubhashblock=tcp://127.0.0.1:28332 \
  -fallbackfee=0.00001000
bitcoind -regtest -datadir="$RUNTIME/node-b" -daemon \
  -server=1 -rpcuser="$RPC_USER" -rpcpassword="$RPC_PASS" \
  -rpcbind=127.0.0.1 -rpcallowip=127.0.0.1 -rpcport=18453 \
  -bind=127.0.0.1:18555 -port=18555 -listen=1 \
  -connect=127.0.0.1:18444 \
  -fallbackfee=0.00001000

for i in $(seq 1 50); do
  cliA getblockchaininfo >/dev/null 2>&1 && cliB getblockchaininfo >/dev/null 2>&1 && break
  sleep 0.2
done
for i in $(seq 1 50); do
  [[ $(cliA getconnectioncount) -ge 1 ]] && break
  sleep 0.2
done
if [[ $(cliA getconnectioncount) -lt 1 ]]; then
  echo "BCHN node A has no peer; getblocktemplate will fail" >&2
  exit 1
fi

PAYOUT=$(cliA getnewaddress pool-payout)
echo "$PAYOUT" > "$RUNTIME/payout.addr"
BOOT=$(cliA getnewaddress bootstrap)
echo "payout $PAYOUT"
echo "bootstrap: generating 1 block with generatetoaddress (setup only)"
cliA generatetoaddress 1 "$BOOT" >/dev/null
START_HEIGHT=$(cliA getblockcount)
echo "start height $START_HEIGHT (pool must mine from $((START_HEIGHT+1)))"

# Pool
WB_COIN=bch \
WB_RPC_URL=http://127.0.0.1:18443 \
WB_RPC_USER="$RPC_USER" \
WB_RPC_PASSWORD="$RPC_PASS" \
WB_ZMQ_HASHBLOCK=tcp://127.0.0.1:28332 \
WB_PAYOUT_MODE=fixed \
WB_PAYOUT_ADDRESS="$PAYOUT" \
WB_COINBASE_TAG=/wizard-blocks-regtest/ \
WB_STRATUM_LISTEN=127.0.0.1:3333 \
WB_API_LISTEN=127.0.0.1:8080 \
WB_UI_LISTEN=127.0.0.1:8420 \
WB_UI_ADMIN_PASSWORD=regtest-admin \
WB_VARDIFF_INITIAL=1 \
WB_VARDIFF_MIN=1e-12 \
WB_LOG_LEVEL=info \
WB_LOG_FORMAT=text \
WB_DATA_DIR="$RUNTIME/engine" \
WB_POLL_INTERVAL_MS=500 \
  "$RUNTIME/wizard-blocks" >"$RUNTIME/logs/engine.log" 2>&1 &
echo $! >> "$RUNTIME/pids"

for i in $(seq 1 50); do
  grep -q 'new block template' "$RUNTIME/logs/engine.log" && break
  sleep 0.2
done
if ! grep -q 'new block template' "$RUNTIME/logs/engine.log"; then
  echo "pool did not issue a template:" >&2
  cat "$RUNTIME/logs/engine.log" >&2
  exit 1
fi

"$RUNTIME/testminer" -addr 127.0.0.1:3333 -user rig1 -pass x -threads 2 \
  -min-zero-bits 16 -mask 0x1fffe000 -version-mode bip310 \
  >"$RUNTIME/logs/testminer.log" 2>&1 &
MINER_PID=$!
echo "$MINER_PID" >> "$RUNTIME/pids"

TARGET=$((START_HEIGHT + MIN_POOL_BLOCKS))
for i in $(seq 1 100); do
  H=$(cliA getblockcount)
  echo "height $H (want >= $TARGET)"
  [[ $H -ge $TARGET ]] && break
  sleep 0.3
done
H=$(cliA getblockcount)
if [[ $H -lt $TARGET ]]; then
  echo "pool did not mine enough blocks" >&2
  exit 1
fi

# Include a mempool transaction so the merkle path is not coinbase-only.
# Coinbase maturity on BCH is 100, so wait if this run is still short.
if [[ $(cliA getblockcount) -lt 102 ]]; then
  echo "waiting for coinbase maturity before sending a wallet tx"
  for i in $(seq 1 200); do
    [[ $(cliA getblockcount) -ge 102 ]] && break
    sleep 0.3
  done
fi
DEST=$(cliA getnewaddress mempool-dest)
TXID=$(cliA sendtoaddress "$DEST" 1.25)
echo "mempool tx $TXID"
for i in $(seq 1 80); do
  SIZE=$(cliA getmempoolinfo | python3 -c 'import json,sys; print(json.load(sys.stdin)["size"])')
  [[ $SIZE = 0 ]] && break
  sleep 0.2
done

kill "$MINER_PID" 2>/dev/null || true
sleep 0.5

python3 - "$RUNTIME" "$PROOF" "$PAYOUT" "$TXID" "$START_HEIGHT" <<'PY'
import json, os, subprocess, sys
runtime, proof, payout, txid, start = sys.argv[1:]
start = int(start)
user = open(os.path.join(runtime, "rpc.user")).read().strip()
pw = open(os.path.join(runtime, "rpc.pass")).read().strip()
cli_bin = os.path.join(runtime, "bchn/bin/bitcoin-cli")

def cli(*args, port=18443, datadir="node-a"):
    cmd = [cli_bin, "-regtest", f"-datadir={runtime}/{datadir}",
           f"-rpcuser={user}", f"-rpcpassword={pw}", f"-rpcport={port}", *map(str, args)]
    out = subprocess.check_output(cmd).decode().strip()
    try:
        return json.loads(out)
    except json.JSONDecodeError:
        return out

info = cli("getblockchaininfo")
json.dump(info, open(os.path.join(proof, "getblockchaininfo.json"), "w"), indent=2)
info_b = cli("getblockchaininfo", port=18453, datadir="node-b")
height = int(info["blocks"])
va = cli("validateaddress", payout)
script = va["scriptPubKey"]

pool_ok = 0
tx_height = None
for h in range(1, height + 1):
    bh = cli("getblockhash", h)
    b = cli("getblock", bh, 2)
    cb = b["tx"][0]
    paid = any(o["scriptPubKey"]["hex"] == script for o in cb["vout"])
    if h <= start:
        if paid:
            raise SystemExit(f"bootstrap height {h} unexpectedly pays the pool")
        json.dump(b, open(os.path.join(proof, f"getblock-{h}.json"), "w"), indent=2)
        continue
    if not paid:
        raise SystemExit(f"height {h} coinbase does not pay {payout}")
    if b["previousblockhash"] != cli("getblockhash", h - 1):
        raise SystemExit(f"height {h} prevhash mismatch")
    pool_ok += 1
    if txid in [t["txid"] for t in b["tx"]]:
        tx_height = h
        json.dump(b, open(os.path.join(proof, f"getblock-{h}-with-tx.json"), "w"), indent=2)

for h in (start + 1, 150 if height >= 150 else start + 1, height):
    bh = cli("getblockhash", h)
    json.dump(cli("getblock", bh, 2), open(os.path.join(proof, f"getblock-{h}.json"), "w"), indent=2)

import urllib.request
stats = json.load(urllib.request.urlopen("http://127.0.0.1:8080/stats"))
json.dump(stats, open(os.path.join(proof, "pool-stats.json"), "w"), indent=2)

summary = {
    "network": "regtest",
    "bchn": cli("getnetworkinfo")["subversion"],
    "payout": payout,
    "payout_script": script,
    "start_height": start,
    "final_height": height,
    "bestblockhash": info["bestblockhash"],
    "peer_height": info_b["blocks"],
    "pool_blocks_paying_payout": pool_ok,
    "pool_blocks_found_stats": stats["pool"]["blocks_found"],
    "mempool_txid": txid,
    "mempool_tx_height": tx_height,
}
json.dump(summary, open(os.path.join(proof, "summary.json"), "w"), indent=2)
print(json.dumps(summary, indent=2))
if pool_ok < 8:
    raise SystemExit("fewer than 8 pool blocks")
if tx_height is None:
    raise SystemExit("mempool tx was not mined by the pool")
if stats["pool"]["blocks_found"] < 8:
    raise SystemExit("pool stats blocks_found < 8")
PY

grep -E 'BLOCK FOUND|BLOCK ACCEPTED|payout address verified|new block template|block check passed|connected to node' \
  "$RUNTIME/logs/engine.log" > "$PROOF/engine-excerpts.log" || true

echo "proof written to $PROOF"
echo "nodes and pool left running; stop with ./testnet/stop.sh"
