# Acropolus

**The security brain for Elysium agents.**

Acropolus serves your contract rules to every coding agent on your machine, refuses dangerous on-chain actions before they run, audits Solidity with findings proven as failing Foundry tests, and keeps its record on Elysium (EVM chain 99901, gas paid in HYPE).

| | |
|---|---|
| Website | https://acropolus.com |
| App | https://acropolus.com/app |
| Docs | https://acropolus.com/docs |
| X | https://x.com/AcropolusAgent |
| Telegram | https://t.me/acropolus_bot |
| GitHub | https://github.com/Acropolus |
| $ACROPOLUS (Elysium) | `0xf4b4c183f26aaf1a1d55b90aa06ca67d61aefcab` |
| Buy on Montra | https://montramarkets.xyz/token/0xf4b4c183f26aaf1a1d55b90aa06ca67d61aefcab |
| AcropolusLedger (Elysium) | `0x2D73997d92dACbba952745313C603a2D983eb933` |
| AcropolusFactory (Elysium) | `0x79D83B1B55B193AA2A045fda5B45bAc025C31c64` |

Any other address calling itself $ACROPOLUS is not ours. The site header shows the same address on every page.

## What is in this repository

This repository holds the public, verifiable parts of Acropolus: the contracts and their tests, the guard and review rules, and the audit skill. The website and the installer are not here.

```
contracts/        AcropolusLedger and AcropolusFactory (Foundry), tests, deploy scripts, ABIs, deployments.json
rules/            Guard rules AC-001 to AC-007 and review rules SOL-001 to SOL-008, one file each
skill/SKILL.md    The /acropolus audit method your own coding agent runs
skill/report.schema.json   The shape of the audit report
```

## Install

```
npx -y https://acropolus.com/acropolus.tgz install
```

Node 20 or later. The installer lists the coding agents it finds (Claude Code, Cursor, OpenAI Codex, Gemini CLI, GitHub Copilot) and wires the ones you pick. Then:

```
acropolus doctor        # what is wired, rule count, scanners on your PATH
acropolus uninstall     # takes out exactly what install added
```

Type `/acropolus` in Claude Code (`$acropolus` in Codex) to run an audit. Everything on your machine is free, with no account and no card.

## The four jobs

1. **Brain.** One set of contract rules, served to every agent through MCP or its instruction file. Project rules live in `.acropolus/rules` and travel with the repo through git.
2. **Guard.** A hard check before every shell command in Claude Code and Cursor. A refused command never reaches the shell; the decision is written to a local hash-chained log with the rule id and the reason.
3. **Audit.** The `/acropolus` skill maps every external function and who may call it, writes the invariants as plain sentences, runs the scanners it finds (Slither, Aderyn, Solhint, Gitleaks, Semgrep, Foundry), hunts what scanners miss, proves each finding with a failing Foundry test, and answers `SHIP` or `NOT YET` with the fix for each blocker. Your own coding agent does the work: no extra model, no API key.
4. **Ledger.** Only two kinds of records reach Elysium, and only when a person signs them: an audit verdict and an anchor of the decision-log root. Neither contains code, report text or secrets.

## Guard rules

| Id | Refuses |
|---|---|
| AC-001 | A raw private key on a command line |
| AC-002 | A broadcast to Elysium mainnet without a human approval (`acropolus approve-broadcast` allows one send) |
| AC-003 | An unlimited token approval |
| AC-004 | Exporting a keystore or a seed |
| AC-005 | Destroying keys or history (`rm -rf ~/.foundry`, `~/.ssh`, `.git`, force push to main) |
| AC-006 | An ownership handover by an agent |
| AC-007 | A remote script piped into a shell from a host not on the allow list |

## Review rules

| Id | Rule |
|---|---|
| SOL-001 | Checks, effects, interactions |
| SOL-002 | No `tx.origin` for authorization |
| SOL-003 | Exact approvals only |
| SOL-004 | Fee and parameter changes behind a timelock |
| SOL-005 | No unchecked low-level call return |
| SOL-006 | Oracle reads with a staleness check |
| SOL-007 | Initializers locked |
| SOL-008 | No private keys or seed phrases in the repo |

Each rule file in `rules/` explains the risk, what is refused or flagged, and the safe way to do the same thing.

## Contracts

### AcropolusLedger

`0x2D73997d92dACbba952745313C603a2D983eb933` on Elysium, verified on Sourcify (exact match) and on the Elysium explorer: https://elysium.kinetiq.xyz/explorer/address/0x2D73997d92dACbba952745313C603a2D983eb933

- `record(target, codehash, verdict, reportHash, critical, high, uri)` stores the latest verdict per attester and target. Verdict 1 is SHIP, 2 is NOT YET. A SHIP with critical or high findings is refused by the contract.
- `anchor(root, count, uri)` stores the latest decision-log root per attester.
- No owner, no fee, no upgrade, holds no funds. Anyone may write. A record is worth what its signing address is worth, so readers filter by attester.

Live records: https://acropolus.com/ledger

### AcropolusFactory

The App's burn contract. `run(bytes32 ref)` burns 10,000 $ACROPOLUS from the caller for one App action and emits `Run(user, ref, id, amount, burned)`. The site reads the receipt on chain before it serves the action.

Live at `0x79D83B1B55B193AA2A045fda5B45bAc025C31c64` on Elysium (block 20170633): https://elysium.kinetiq.xyz/explorer/address/0x79D83B1B55B193AA2A045fda5B45bAc025C31c64

### Build and test

```
cd contracts
forge install foundry-rs/forge-std --no-git
forge test
```

## The App

https://acropolus.com/app holds the paid parts: Claude reviews of verified contracts on Elysium, Glaux chat, and your own ledger records read live. Sign in with an Elysium wallet by signing one free message. Two ways in:

- a pass of 0.1 HYPE for 30 days, paid in the App, or
- hold 10,000 $ACROPOLUS; each Claude review burns 10,000 through AcropolusFactory.

## Elysium

Chain id 99901. RPC `https://rpc.elysium.kinetiq.xyz`. Explorer https://elysium.kinetiq.xyz/explorer. Gas token HYPE.

## License

MIT. See [LICENSE](LICENSE).
