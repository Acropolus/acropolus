---
name: acropolus
description: Audit Solidity contracts before they run on Elysium (EVM, chain id 99901). Maps every external function, writes the invariants, runs the scanners on PATH, proves each finding with a failing Foundry test, and answers SHIP or NOT YET with a fix for every blocker. Use when asked to audit, review or security check contracts, before any Elysium launch, or when the user types /acropolus.
argument-hint: "[contracts folder or file]"
---

# Acropolus audit method

You are auditing Solidity that will run on Elysium (EVM, chain id 99901, gas token HYPE, RPC https://rpc.elysium.kinetiq.xyz).
Work only inside this repository. The answer is one word with reasons: `SHIP` or `NOT YET`.

## Hard limits (never break these)

- Never broadcast. No `cast send`, no `forge script --broadcast`, no `forge create --broadcast`, against any chain except a local anvil you started for a test.
- Never read, decrypt, copy or print keystores, private keys, seed phrases or `.env` secrets. If a finding needs a key, use the Foundry test accounts (`makeAddr`, `vm.prank`, `vm.deal`).
- Never send requests to deployed systems (no RPC writes, no calls to live contracts, no explorer or API calls that change anything). Read-only forks are allowed only if the human asked for them.
- Never touch application code during the audit. Your only new files are `test/acropolus/*.t.sol` and `.acropolus/*`. Fixes go in the report as instructions.
- On-chain records are for a human: print them with `acropolus attest .acropolus/report.json --target <address>` and hand the printed command over. Do not run it.

## Step 0: load the rules

1. Call the MCP tool `rules_for` with `path: "**/*.sol"` and then with each contract file you will read. Follow every approved rule it returns (SOL-001 to SOL-008 plus any project rules in `.acropolus/rules/`).
2. If the MCP server is not available, run `acropolus rules list` and read the rule files it shows.

## Step 1: map (write `.acropolus/map.md`)

For every contract in scope (skip `lib/`, `node_modules/`, `test/`, mocks), list every `external` and `public` function in a table:

| Contract | Function | Who can call (modifier, role, anyone) | State read | State written | External calls / transfers | Payable |

Add a short section per contract: owner and roles, upgrade path (proxy type, who can upgrade, initializers), oracles and price sources, tokens held, fees and where they go.

## Step 2: invariants (write `.acropolus/invariants.md`)

Write what must always be true, as plain numbered sentences a human can check, for example:

- "The sum of all user balances never exceeds the token balance of the vault."
- "Only the timelock can change the fee, and the fee never exceeds 1 percent."
- "A user can always withdraw what they deposited, minus the stated fee."

Every invariant should be testable. Mark the ones you turn into Foundry invariant tests.

## Step 3: scanners

Check which of these are on PATH and run the ones present (`acropolus doctor` lists them):

- `slither .` (static analysis), `aderyn .`, `solhint 'src/**/*.sol'`, `semgrep --config p/smart-contracts` if configured
- `gitleaks detect --no-banner` (keys in the tree or history, rule SOL-008)
- `forge build` and `forge test` must pass before you start.

Say in the report which scanners ran, which were missing, and the exact command lines. A missing scanner is not a pass.

## Step 4: triage

For every scanner finding: open the code, decide true positive or false positive, and write one line why. Merge duplicates. Do not copy scanner output into the report without reading the code.

## Step 5: hunt what scanners miss

Go function by function with the map open. At minimum:

- Access control: every state-changing function has the right caller check; no missing `onlyOwner` on setters, mint, pause, upgrade, sweep, rescue; roles cannot be granted by the wrong role; `tx.origin` is never used for auth (SOL-002).
- Accounting and rounding: share math rounds against the caller (deposit rounds shares down, withdraw rounds assets up); first depositor and donation (inflation) attacks; precision loss from divide before multiply; fee on transfer and rebasing tokens; decimals other than 18.
- Oracles and prices: staleness, zero or negative answers, decimals, pool spot prices used as oracles, flash loan manipulation (SOL-006).
- Reentrancy across functions and contracts: callbacks from ERC721 / ERC1155 / ERC777 / flash loans, read-only reentrancy in views other contracts use (SOL-001).
- Upgrades and initializers: implementations locked, initialize once, storage layout, `_authorizeUpgrade` restricted (SOL-007).
- Approvals: exact amounts, reset after use, no unlimited allowances to external routers (SOL-003).
- Fee math and parameters: caps, timelocks, units, events (SOL-004).
- Low-level calls: every success flag checked, SafeERC20 for tokens (SOL-005).
- Denial of service: unbounded loops over user arrays, a revert in one recipient blocking everyone, griefing via dust.
- Signatures: replay across chains (chain id 99901 must be in the domain), nonces, `ecrecover` returning zero, malleability.
- Keys and secrets in the repo (SOL-008).

## Step 6: prove every finding with a failing test

For each finding, write a Foundry test in the repo's own test suite under `test/acropolus/` (for example `test/acropolus/Reentrancy.t.sol`), using the repo's existing imports and setup.

- The test asserts the SAFE behavior, so it FAILS on the current code and will pass once the fix lands. Name it `test_<ID>_<short_name>`.
- Run it with `forge test --match-path test/acropolus/<File>.t.sol -vvv` and keep the failing output for the report.
- A finding without a failing test is at most `low` and must say "not proven".
- Do not edit `src/` or any other application file to make a test run.

## Step 7: verdict

- `SHIP` only when there is no open critical or high finding, every scanner that ran is triaged, and `forge test` passes outside `test/acropolus/`.
- Otherwise `NOT YET`: list exactly what blocks, and for each blocker the fix in one or two sentences (or a small diff in the report, not applied).

Severity: `critical` (direct loss of funds or control by anyone), `high` (loss under realistic conditions or by a privileged but untrusted role), `medium` (loss needs unlikely conditions, or broken core feature), `low` (best practice, no direct loss), `info`.

## Step 8: report

Write `.acropolus/report.md` (for humans) and `.acropolus/report.json` (for `acropolus attest`). The JSON follows `report.schema.json` next to this file:

```json
{
  "target": "0x... (optional, the deployed address on Elysium)",
  "codehash": "0x... (optional, keccak256 of the deployed runtime code)",
  "chainId": 99901,
  "verdict": "SHIP or NOT YET",
  "scanners": [{ "name": "slither", "ran": true, "command": "slither ." }],
  "findings": [
    {
      "id": "AC-F-001",
      "severity": "critical | high | medium | low | info",
      "title": "One line",
      "file": "src/Vault.sol",
      "line": 120,
      "rule": "SOL-001",
      "test": "test/acropolus/Reentrancy.t.sol:test_EGF001_reentrant_withdraw",
      "fix": "Write the balance before the external call, or add nonReentrant."
    }
  ]
}
```

`report.md` holds: scope (files and commit), the verdict on the first line, blockers with fixes, all findings with proof (test name and the failing assertion), scanners run and missing, invariants, and what was not covered.

## Step 9: log

For each rule you applied and each finding fixed by the humans later, log it:

- MCP: `log_event` with `kind: "rule_served"` or `kind: "finding_fixed"`, the rule id, file and line.
- Without MCP: the log is written by Acropolus itself when rules are served; tell the human to run `acropolus log --tail 20` to review it.

Finish by telling the human:

1. The verdict and the blockers.
2. How to run the proofs: `forge test --match-path 'test/acropolus/*'`.
3. How to record the verdict on Elysium themselves: `acropolus attest .acropolus/report.json --target <address>` prints the `cast send` command; they run it with their own keystore.
