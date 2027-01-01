# BCH regtest proof run

This folder reproduces a local Bitcoin Cash **regtest** mining run of
Wizard-Blocks. Nothing here talks to mainnet, chipnet, or testnet4, and
nothing is published.

## Why regtest

Regtest is a private chain with trivial proof-of-work (`bits=207fffff`,
difficulty ≈ 4.66e-10). A CPU miner finds blocks in milliseconds, so the
pool's template, coinbase, merkle, header, share, and `submitblock` path
can be checked against a real Bitcoin Cash Node without waiting on a
public testnet. Chipnet/testnet4 would also work, but they need a long
sync and still depend on the 20-minute minimum-difficulty rule.

Bitcoin Cash Node refuses `getblocktemplate` unless it has at least one
peer and is out of initial block download. The script therefore starts
**two** connected BCHN regtest nodes and mines **one** bootstrap block
with `generatetoaddress`. Every later block is found by the pool.

## What the repo contains

This repository is the **pool / solo-mining engine** (`cmd/wizard-blocks`),
not a BCH full node. Consensus (ASERT, block validity, UTXO) lives in
Bitcoin Cash Node. The engine asks the node for `getblocktemplate`, builds
Stratum jobs, and submits solved blocks with `submitblock`.

## Requirements

- Linux x86_64
- Go 1.24+
- `curl`, `python3`, `tar`
- Outbound HTTPS to download Bitcoin Cash Node 29.2.0

## Run

```sh
./testnet/run-bch-regtest.sh
```

Defaults:

| item | value |
|---|---|
| BCHN | 29.2.0 official linux tarball, SHA256 checked |
| network | regtest |
| pool payout | a fresh `bchreg:` address from node A's wallet |
| Stratum | `127.0.0.1:3333` |
| miner | `cmd/testminer`, 2 threads, ≥16 leading zero bits |
| pool blocks | at least 8 after the bootstrap block, then one mempool tx is mined in |

Runtime data, logs, and RPC credentials stay under `testnet/runtime/`
(gitignored). Stop everything with:

```sh
./testnet/stop.sh
```

## Proof collected

After a successful run, `testnet/runtime/proof/` contains:

- `getblockchaininfo.json` from the mining node
- `getblock` dumps for the bootstrap block, the first pool block, the
  first post-halving block (height 150), and a block that includes a
  wallet transaction
- pool `/stats`
- engine log excerpts showing `BLOCK FOUND` / `BLOCK ACCEPTED`

A recorded run from this review is in [`evidence/PROOF.md`](evidence/PROOF.md).
