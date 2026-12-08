# AcropolusLedger

An immutable public record on Elysium (chain id 99901) of Acropolus audit verdicts and decision-log anchors.

- `record(target, codehash, verdict, reportHash, critical, high, uri)` stores the latest verdict per (attester, target)
  and emits `Verdict`. Verdict 1 = SHIP, 2 = NOT YET. A SHIP cannot list critical or high findings.
- `anchor(root, count, uri)` stores the latest decision-log root per attester and emits `Anchored`. The count never goes down.
- Views: `latest(attester, target)`, `latestAnchor(attester)`, `records()`, `anchors()`, `VERSION`.

## Why there is no owner

Nothing here needs an admin. There is no owner, no fee, no upgrade path, no payable function, no funds held and no
external call. Anyone may write; a record is worth what its attester address is worth. Readers filter by attester.
What is written cannot be changed or removed by anyone, including us.

## Reading

History is read with `eth_getLogs` only (no subgraph); every field is in the events.

```
export RPC=https://rpc.elysium.kinetiq.xyz
cast call $LEDGER "VERSION()(string)" --rpc-url $RPC
cast call $LEDGER "records()(uint256)" --rpc-url $RPC
cast call $LEDGER "latest(address,address)((bytes32,bytes32,uint64,uint64,uint64,uint32,uint32,uint8))" $ATTESTER $TARGET --rpc-url $RPC
cast call $LEDGER "latestAnchor(address)((bytes32,uint64,uint64,uint64,uint64))" $ATTESTER --rpc-url $RPC
cast logs --from-block 0 --address $LEDGER "Verdict(uint256,address,address,bytes32,uint8,bytes32,uint32,uint32,string)" --rpc-url $RPC
```

## Develop

```
forge test          # unit, fuzz and invariant tests
forge snapshot --snap gas.txt
```

Source in `src/`, tests in `test/`, deploy script in `script/`, ABI in `abi/AcropolusLedger.json`.

## Launch

The owner runs the staged mainnet launch in their own Terminal (types the keystore password there):

```
DEPLOY_CONFIRMED=1 bash "$HOME/USELESS JOURNEY/acropolus/tools/launch.sh"
```

# AcropolusFactory (staged, not launched)

Pays for one App action on acropolus.com (for now: one Claude contract review run) by burning 10,000 $ACROPOLUS.
The token address is fixed at deployment; `amount = 10_000 * 10 ** decimals()` (decimals above 30 are refused).

- `run(bytes32 ref)` (selector `0xef6ac0f0`) pulls `amount` from the caller with transferFrom (approve the factory
  first), requires that exactly `amount` arrived, then calls the token's own `burn(uint256)`. If burn reverts, is
  missing or does nothing, the amount goes to `0x000000000000000000000000000000000000dEaD` instead.
  Ids count from 1; `runs()` is the count.
- `event Run(address indexed user, bytes32 indexed ref, uint256 indexed id, uint256 amount, bool burned)`,
  topic0 `0x0df9fccc5e78f04d8e75e162044c523c1f93c678d353722b7853575542dfae23`. burned is false for the dead-address path.
- ref is chosen by the site per action: `keccak256("review:" + lowercase contract address)` for a review. The server
  reads the Run log from the receipt (emitter = the factory, user, ref, amount) and serves each id once.
- No owner, no fee, no upgrade, no withdraw, nothing payable. Tokens sent to it directly stay locked.

```
forge test --match-contract AcropolusFactoryTest                                   # unit and fuzz tests
FACTORY_FORK_TOKEN=0x... forge test --match-contract AcropolusFactoryForkTest -vv   # rehearsal on an Elysium fork
```

Launch, once $ACROPOLUS is live on Montra (owner's Terminal; runs the tests and the fork rehearsal, asks for the
symbol as typed confirmation, then the keystore password; adds a "factory" entry to `deployments.json`):

```
bash "$HOME/USELESS JOURNEY/acropolus/tools/launch-factory.sh" <TOKEN_CA>
```

ABI in `abi/AcropolusFactory.json` (`forge inspect AcropolusFactory abi --json`).
