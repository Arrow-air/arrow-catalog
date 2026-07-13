// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IArrowSettlement — Arrow DAO marketplace settlement rail (AIP-009)
/// @notice Frozen v1 interface, 2026-07-12. Changes require re-sync with the
///         arrow-store chain watcher and checkout integration.
///
/// Design summary:
///  - One payment per order (matches arrow-store's one-checkout-group-per-order).
///  - Payment is pulled in USDC from msg.sender (permissionless: works for a
///    direct wallet, Crossmint's settlement path, or any relayer).
///  - The split is atomic: manufacturer payout + DAO commission in one tx.
///  - The DAO commission is passed as an absolute amount (the catalog carries
///    per-item daoFeeBps, so an order's aggregate fee is not a single bps
///    value). The contract guards it against per-manufacturer min/max bps
///    bounds set by the DAO multisig, so neither a buggy nor a compromised
///    store frontend can zero the commission or gouge a manufacturer.
///  - commitmentHash anchors the store's private order record (see
///    arrow-store src/server/commitment.ts) on-chain without exposing PII.
///  - No escrow, no refunds on-chain in v1 (manual policy), no upgradability.
interface IArrowSettlement {
    // ---------------------------------------------------------------- events

    /// @notice Emitted when the DAO multisig registers/updates a manufacturer.
    event ManufacturerSet(
        bytes32 indexed manufacturerId,
        address payout,
        bool active,
        uint16 minFeeBps,
        uint16 maxFeeBps
    );

    /// @notice Emitted when the DAO treasury address changes.
    event TreasurySet(address treasury);

    /// @notice The event the arrow-store chain watcher consumes.
    /// @param orderRef        keccak256 of the store's order id (utf-8).
    /// @param manufacturerId  keccak256 of the catalog manufacturer id (utf-8).
    /// @param commitmentHash  arrow-store order commitment hash (v1 scheme).
    /// @param payer           msg.sender that funded the settlement.
    /// @param amount          total order amount in USDC (6 decimals).
    /// @param daoFee          portion of `amount` sent to the DAO treasury.
    event OrderSettled(
        bytes32 indexed orderRef,
        bytes32 indexed manufacturerId,
        bytes32 commitmentHash,
        address payer,
        uint256 amount,
        uint256 daoFee
    );

    // ---------------------------------------------------------------- errors

    error AlreadySettled(bytes32 orderRef);
    error UnknownOrInactiveManufacturer(bytes32 manufacturerId);
    error FeeOutOfBounds(uint256 daoFee, uint256 amount);
    error ZeroAmount();
    error ZeroAddress();
    error InvalidFeeBounds();

    // ----------------------------------------------------------------- views

    /// @notice The USDC token this deployment settles in (immutable).
    function usdc() external view returns (address);

    /// @notice DAO treasury receiving the commission share.
    function treasury() external view returns (address);

    /// @notice Manufacturer registry entry.
    function manufacturers(bytes32 manufacturerId)
        external
        view
        returns (address payout, bool active, uint16 minFeeBps, uint16 maxFeeBps);

    /// @notice Commitment hash for a settled order; bytes32(0) if unsettled.
    ///         Doubles as the replay guard.
    function settledCommitment(bytes32 orderRef) external view returns (bytes32);

    // ------------------------------------------------------------ settlement

    /// @notice Settle an order: pull `amount` USDC from msg.sender, forward
    ///         `amount - daoFee` to the manufacturer payout wallet and
    ///         `daoFee` to the DAO treasury, and anchor `commitmentHash`.
    /// @dev    Permissionless. Requires prior USDC approval by msg.sender.
    ///         Reverts if the order was already settled, the manufacturer is
    ///         unknown/inactive, or daoFee is outside the manufacturer's
    ///         [minFeeBps, maxFeeBps] bounds of `amount`. Not callable while
    ///         paused.
    function settle(
        bytes32 orderRef,
        bytes32 commitmentHash,
        bytes32 manufacturerId,
        uint256 amount,
        uint256 daoFee
    ) external;

    // --------------------------------------------------- owner (DAO multisig)

    function setManufacturer(
        bytes32 manufacturerId,
        address payout,
        bool active,
        uint16 minFeeBps,
        uint16 maxFeeBps
    ) external;

    function setTreasury(address newTreasury) external;

    function pause() external;

    function unpause() external;
}
