#!/usr/bin/env bash
# Stop the local BCHN nodes, pool, and test miner started by run-bch-regtest.sh.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RUNTIME=${WB_REGTEST_RUNTIME:-$ROOT/testnet/runtime}
if [[ -f $RUNTIME/pids ]]; then
  while read -r pid; do
    [[ -n ${pid:-} ]] || continue
    kill "$pid" 2>/dev/null || true
  done < "$RUNTIME/pids"
fi
if [[ -x $RUNTIME/bchn/bin/bitcoin-cli && -f $RUNTIME/rpc.user ]]; then
  user=$(cat "$RUNTIME/rpc.user")
  pass=$(cat "$RUNTIME/rpc.pass")
  "$RUNTIME/bchn/bin/bitcoin-cli" -regtest -datadir="$RUNTIME/node-a" -rpcuser="$user" -rpcpassword="$pass" -rpcport=18443 stop >/dev/null 2>&1 || true
  "$RUNTIME/bchn/bin/bitcoin-cli" -regtest -datadir="$RUNTIME/node-b" -rpcuser="$user" -rpcpassword="$pass" -rpcport=18453 stop >/dev/null 2>&1 || true
fi
echo "stopped processes listed in $RUNTIME/pids (if any)"
