# Prompt: investigate duplicate shares from rented hashrate

Paste everything below the line into a new Claude Code session on the Wizard-Blocks repo.

---

Investigate why the Wizard-Blocks engine (BCH and BTC pools; same code, `internal/stratum`) reports many
**duplicate** shares when a high-hashrate rental (NiceHash / MiningRigRentals, 1–50 PH/s on one or a few
connections, AsicBoost "virtual" miners) points at it, while small home miners (NerdAxe/Bitaxe) show none.
The owner suspects an extranonce bug (extranonce1 / extranonce2 / `mining.extranonce.subscribe`), which is a
common pool issue with rental proxies. Find the actual root cause; do not guess.

Rules
- Do not merge to main, tag, build or pin images without asking. Ask before changing any pass criterion.
- No public ports or router changes. No session links in commits.
- Any fix needs a test that fails before it and passes after, plus the repo's 30/30 regtest rule before release.
- Answers to the owner: very short.

What the code does today (verify, don't trust)
- `internal/stratum/server.go`: each connection gets a unique 4-byte extranonce1 (`allocEn1Locked`, counter
  from a random seed, never reused while in use). Extranonce2 size is 8 (`WB_EXTRANONCE2_SIZE`, 2..8).
- `internal/stratum/session.go`: `mining.extranonce.subscribe` is acknowledged with `true`, and
  `mining.set_extranonce` is never sent. Subscribe replies `[[set_difficulty, en1],[notify, en1]], en1, 8`.
- Duplicates: `Server.seen(gen, headerHash)`, one set per block generation across all sessions, pruned on
  clean jobs and cleared at 4,000,000 entries. A share is a duplicate only if the exact same header hash
  was already accepted in that generation.
- Version rolling: several version interpretations are tried; the lowest hash is kept (`version.go`).

Questions to answer, with evidence
1. Are these real resubmissions (identical en1+en2+ntime+nonce+version) or a pool-side error? Add a
   debug log on every duplicate with session en1, worker, job id, en2, ntime, nonce, version bits, chosen
   interpretation, time since the first copy, and whether the first copy came from the same session.
2. Does any rental proxy expect `mining.set_extranonce` or an extranonce1 size other than 4, or an
   extranonce2 size other than 8 (NiceHash documents its requirements)? Do they split extranonce2
   among their ASICs, and is 8 bytes leaving enough room?
3. Do duplicates track low difficulty (shares faster than about 1 per second per connection), vardiff changes,
   `clean_jobs`, new-block notifies, slow replies under load (the proxy resending after a timeout), or
   reconnects?
4. Can a share's version interpretation make two different submits map to the same header, or one submit
   be counted twice? Can a block-solving share be both submitted and rejected as a duplicate?
5. Is the 4M-entry clear or the generation pruning able to create false duplicates or miss real ones?
6. Compare with ckpool and public-pool: their extranonce sizes, `extranonce.subscribe` handling and
   duplicate checks.

How to test
- Write a fake rental proxy in Go (test only) that opens one connection, sends `mining.extranonce.subscribe`,
  and splits extranonce2 among 100–1000 simulated ASICs the way NiceHash does. Also add cases that resend on
  reply timeout and that reconnect mid-block. Run it with `-race` against the real server at 50 PH/s
  equivalent and at too-low and too-high difficulty. Count duplicates by cause.
- Ask the owner for engine logs from a rental with duplicates (Settings → logs, or `docker logs` of the
  BCH engine) and for the rental site's own reject stats.

Deliver: the root cause with the log or test that proves it, the smallest fix (or proof the pool is
correct and the duplicates are real resubmissions from the rental), and recommended rental settings.
