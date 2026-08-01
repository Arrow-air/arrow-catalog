# contracts — Arrow marketplace settlement (AIP-009)

On-chain settlement rail for the Arrow DAO marketplace. Lives in arrow-catalog
because this repo is the canonical protocol layer: the catalog defines products,
manufacturers, offers, and `daoFeeBps`; the settlement contract is where those
records become enforced payment behavior.

`ArrowSettlement` is a deliberately small **settlement splitter**: one USDC payment
per order, atomically split between the manufacturer (seller of record) and the DAO
treasury (marketplace commission), with the arrow-store order commitment hash
anchored on-chain. No escrow, no upgradability, no refund logic in v1.

- Frozen interface + design rationale: [`docs/INTERFACE.md`](docs/INTERFACE.md)
- Interface: [`src/IArrowSettlement.sol`](src/IArrowSettlement.sol)
- Implementation: [`src/ArrowSettlement.sol`](src/ArrowSettlement.sol)
- Consumer: arrow-store checkout + chain watcher (dev plan:
  `arrow-store/docs/v1-dev-plan.md`)

## Trust model

- Owner = DAO multisig (`Ownable2Step`): manufacturer registry, treasury address,
  pause.
- `settle()` is permissionless — correctness is enforced by data (replay guard,
  registry, per-manufacturer fee bounds), not caller identity, so the same entry
  point serves direct USDC wallets, Crossmint card settlement, and relayers.
- A compromised store frontend can neither zero the DAO commission nor gouge a
  manufacturer (fee must fall within DAO-set `[minFeeBps, maxFeeBps]` bounds).

## Develop

```bash
cd contracts
forge build
forge test
```

Dependencies are git submodules (`lib/forge-std` v1.16.2, `lib/openzeppelin-contracts`
v5.6.1) — clone with `--recurse-submodules` or run `git submodule update --init`.

Deploy target: Base (proposed; final call with Erick — contract is chain-agnostic).
Testnet: Base Sepolia, paired with Crossmint staging.

## Deploy

Scripts read everything from the environment so one script serves every chain:

```bash
# Local dev stack for arrow-store (anvil + mock USDC + seeded registry + funded buyer)
anvil
forge script script/DevStack.s.sol --tc DevStack \
  --rpc-url http://127.0.0.1:8545 --private-key <anvil key 0> --broadcast

# Base Sepolia (chain id 84532; Circle USDC 0x036CbD53842c5426634e7929541eC2318f3dCF7e)
USDC_ADDRESS=0x036CbD53842c5426634e7929541eC2318f3dCF7e \
TREASURY_ADDRESS=<treasury> OWNER_ADDRESS=<owner> \
forge script script/Deploy.s.sol --rpc-url https://sepolia.base.org \
  --private-key <deployer> --broadcast

# Register catalog manufacturers on testnet (ids = keccak256 of catalog id)
SETTLEMENT_ADDRESS=<deployed> THOMAS_TEXAS_PAYOUT=<addr> JULIUS_GERMANY_PAYOUT=<addr> \
forge script script/SeedTestnet.s.sol --rpc-url https://sepolia.base.org \
  --private-key <owner> --broadcast
```

Mainnet is **not** a script run: owner must be the DAO multisig, registration and
fee bounds are multisig actions, and deployment waits on independent review +
Erick sign-off (see Status).

## Status

- [x] Interface frozen (2026-07-12)
- [x] Implementation + tests (20 passing, incl. conservation/fee-bound fuzz)
- [x] Base Sepolia deployment + arrow-store watcher integration (2026-08-01):
      `ArrowSettlement` at [`0xe4d1F633C3190FE217a32003f0cc3Aa92524572D`](https://sepolia.basescan.org/address/0xe4d1F633C3190FE217a32003f0cc3Aa92524572D)
      — testnet burner owner/treasury, both catalog manufacturers registered
- [ ] Independent review (bounty candidate) — required before mainnet
- [ ] Erick sign-off: chain, treasury address, initial fee bounds. Bounds data
      points so far: the devkit offer carries a 20% fee, and spare-propellers
      has no fee at all — so thomas-texas needs [0, ≥2000] bps in practice
