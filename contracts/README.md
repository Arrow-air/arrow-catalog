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

## Status

- [x] Interface frozen (2026-07-12)
- [x] Implementation + tests (20 passing, incl. conservation/fee-bound fuzz)
- [ ] Independent review (bounty candidate) — required before mainnet
- [ ] Base Sepolia deployment + arrow-store watcher integration
- [ ] Erick sign-off: chain, treasury address, initial fee bounds
