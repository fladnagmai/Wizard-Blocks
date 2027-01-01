# Recorded BCHN regtest proof (2027-01-01)

This is the run performed while reviewing the pool. Reproduce with
`./testnet/run-bch-regtest.sh`. RPC passwords from the live run are omitted.

## Setup

- Bitcoin Cash Node **v29.2.0** (`/Bitcoin Cash Node:29.2.0/`), two regtest
  processes connected as peers. BCHN will not serve `getblocktemplate`
  without a peer, and a fresh regtest chain starts in IBD.
- Height **1** was mined with `generatetoaddress` to a bootstrap address
  (`6ad4c65b0682f49947e762cd070bfad094fda9b218557df1f4176a6b128fb9a6`).
  That coinbase does **not** pay the pool.
- Wizard-Blocks was started with `WB_COIN=bch`, payout
  `bchreg:qzaddxzh2cvccv45uc7egkdqgm28g9af0u97gc05v9`, tag
  `/wizard-blocks-regtest/`.
- `cmd/testminer` connected over Stratum (`rig1`) with version rolling.

## Chain result

`getblockchaininfo` after the run:

```json
{
  "chain": "regtest",
  "blocks": 289,
  "headers": 289,
  "bestblockhash": "0000ee9cebdf6563fd8f829fb5ce0495267a84d586bb9b7f53216e5fd5fa6c4d",
  "difficulty": 4.656542373906925e-10,
  "initialblockdownload": false
}
```

The peer node reported the same height and tip. Pool `/stats` reported
`blocks_found: 288`, `blocks_pending: 0`. Every height from 2 through 289
was accepted by BCHN and its coinbase paid the pool script
`76a914bad6985756198c32b4e63d9459a046d47417a97f88ac`.

## Sample blocks

| height | hash | coinbase | notes |
|---|---|---|---|
| 1 | `6ad4c65b0682f49947e762cd070bfad094fda9b218557df1f4176a6b128fb9a6` | 50 BCH to bootstrap | `generatetoaddress` setup only |
| 2 | `0000fc82c730458cda9f2482257fce9bc8968f19b6ea8433db44f2b4062ca3cf` | 50 BCH to pool | first pool block; BIP34 `OP_2`; tag present; merkle root = coinbase txid |
| 150 | `000091ad0e1c2f687577c65a8d59b64e3e5d627ce26c5cbdd025fef3caf865ab` | 25 BCH to pool | first block after the 150-block regtest halving |
| 287 | `000082d3fe5d3f6e52dfc0151f7e8a37c369b14749d0e34f6b56da5476472ab6` | 25.00000219 BCH to pool | includes wallet tx `5f1afbbae5ec7d1493e9492a62ccde0b4447992ecd29ef59dfef46764bdcdc19`; merkle root `b83a29b49f6950c2be98094e0013b442d3b6e3344f11b67d507dfdf927be1b85` |
| 289 | `0000ee9cebdf6563fd8f829fb5ce0495267a84d586bb9b7f53216e5fd5fa6c4d` | 25 BCH to pool | tip at proof collection |

Height 2 coinbase scriptSig starts with `52` (`OP_2`) and contains
`/wizard-blocks-regtest/`. Height 287 has `nTx=2`; the non-coinbase txid
is in CTOR order after the coinbase.

## Engine log excerpts

```
connected to node subversion="/Bitcoin Cash Node:29.2.0/" chain=regtest height=1
payout address verified address=bchreg:qzaddxzh2cvccv45uc7egkdqgm28g9af0u97gc05v9
new block template height=2 prev=6ad4c65b0682f49947e762cd070bfad094fda9b218557df1f4176a6b128fb9a6
BLOCK FOUND height=2 hash=0000fc82c730458cda9f2482257fce9bc8968f19b6ea8433db44f2b4062ca3cf worker=rig1 payout=bchreg:qzaddxzh2cvccv45uc7egkdqgm28g9af0u97gc05v9
BLOCK ACCEPTED height=2 hash=0000fc82c730458cda9f2482257fce9bc8968f19b6ea8433db44f2b4062ca3cf
block check passed: the node accepts the block this job would produce
```

ZMQ `hashblock` was connected (`zmq_messages` advanced with each accepted
block). Racing solutions on the same height were recorded `orphaned` or
`stale` and were not counted in `blocks_found`.

## Scripted reproduction

`./testnet/run-bch-regtest.sh` was then run from a clean runtime directory.
It produced a new payout address and mined through the pool again:

- payout `bchreg:qqweaga7hcq3rg87e3fhklyxyp8zt785qq7h8anc5h`
- final height **112**, peer height **112**
- **111** pool blocks paying that address (`blocks_found: 111`)
- mempool tx `e9b6c37d818c4375d2bc788039dbe49ea52b5b80a7627c10d1446bc4da42939c`
  included at height **107**
- tip `0000357faf1e3f7dba26c3bf466030b39b3d46fc9dd0d42a6abb3151aebfe3a4`
