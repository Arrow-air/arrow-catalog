# ArrowSettlement v1 — Interface Freeze

*Frozen 2026-07-12 (AIP-9 working session). This document is the contract between
workstream A (contracts) and workstream B (arrow-store checkout + chain watcher).
Changing anything here after B starts building requires an explicit re-sync.*

## What the contract is (and is not)

A **settlement splitter**: one call takes USDC for one order, pays the manufacturer,
pays the DAO commission, anchors the order commitment hash, emits one event. That's it.

Not in v1: escrow, on-chain refunds, upgradability, multi-token support, partial
payments, subscriptions, per-item on-chain line items.

## Decisions and rationale

### 1. Fee is an absolute amount with registry bps guards
The catalog carries `daoFeeBps` **per item**; an order mixing items means the aggregate
fee is not one bps number. So the store computes `daoFee` (absolute USDC) at order
intake and passes it to `settle()`. Trust guard: each manufacturer registry entry
carries `[minFeeBps, maxFeeBps]` set by the DAO multisig — a compromised or buggy
frontend can neither zero the DAO's commission nor gouge the manufacturer. The fee
inside the bounds is auditable off-chain against the catalog commit stamped on the
order (`catalog_ref`) + the commitment hash.

**Needs Erick's eye:** the bounds model, and initial bounds values per manufacturer.

### 2. `settle()` is permissionless, pulls from `msg.sender`
The payer might be the buyer's wallet (USDC path), Crossmint's settlement contract
(card path), or a relayer. Anyone holding the correct order facts + USDC can settle;
correctness is enforced by data (orderRef replay guard, registry, bounds), not by
caller identity. This is what makes one integration serve every payment front-end.

### 3. IDs are keccak256 of catalog strings
`orderRef = keccak256(utf8(store order id))`, `manufacturerId = keccak256(utf8(catalog
manufacturer id))`. Fixed-cost bytes32 keys on-chain; the store/watcher owns the
mapping back to human IDs. Replay guard: `settledCommitment[orderRef] != 0` → revert.

### 4. One payment per order, exact amount
Matches the store's existing one-checkout-group-per-order invariant and the v0
handoff convention ("one payment per order"). No partials, no overpayment tolerance —
wrong amount reverts, nothing to reconcile.

### 5. Commitment hash anchored at settlement
`commitmentHash` is the store's existing v1 commitment scheme
(`arrow-store/src/server/commitment.ts`): a salted digest of the order's governed
facts, PII-safe by construction. Settlement stores it and the event carries it, so
any settled order is provably tied to exactly one private order record.

### 6. USDC-only, 6 decimals, immutable token address
Catalog prices in USD, settle 1 USD = 1 USDC. Token address is a constructor
immutable; deploying to another chain (Base vs L1 — Erick decision, contract is
chain-agnostic) is just a different constructor arg.

### 7. Ownership & safety
`Ownable2Step` → DAO multisig. `Pausable` on `settle()` only (registry management
stays available while paused). No proxy/upgrade pattern — the contract is small
enough that fixes are a redeploy + store config change.

### 8. Refunds are off-chain policy in v1
Manufacturer returns USDC to the buyer; DAO returns its commission share;
both recorded as order events in the store. On-chain escrow/refund flow is a v2
question once volume justifies it.

## The event the store watcher consumes

```solidity
event OrderSettled(
    bytes32 indexed orderRef,       // keccak256(order id)
    bytes32 indexed manufacturerId, // keccak256(manufacturer id)
    bytes32 commitmentHash,         // arrow-store commitment v1
    address payer,
    uint256 amount,                 // USDC, 6 decimals
    uint256 daoFee
);
```

Watcher procedure (workstream B): subscribe/poll `OrderSettled`, match `orderRef`
against open orders, verify `amount`, `daoFee`, and `commitmentHash` against the
private record, then advance `awaiting_payment → paid` and append the audit event
with the tx hash. Mismatched-but-matching-ref events flag the order for manual
review instead of advancing it.

## Open questions (do not block build)

- Crossmint physical-goods checkout: plain contract call vs their tokenization
  wrapper — answer in staging (workstream B, first spike).
- Whether Crossmint needs a dedicated `settleFor(payer, ...)` variant — only if
  staging shows their caller can't `transferFrom` a prior approval. Would be an
  additive change, not a breaking one.
- Initial min/max fee bps values — Erick.
- Deploy target: Base (proposed) vs Ethereum L1 (cheap lately). Contract is
  chain-agnostic; decision is about Crossmint support + fee predictability during
  spikes + ecosystem adjacency. Testnet target: Base Sepolia (pairs with Crossmint
  staging).
