// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "openzeppelin-contracts/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable2Step, Ownable} from "openzeppelin-contracts/contracts/access/Ownable2Step.sol";
import {Pausable} from "openzeppelin-contracts/contracts/utils/Pausable.sol";
import {IArrowSettlement} from "./IArrowSettlement.sol";

/// @title ArrowSettlement — Arrow DAO marketplace settlement rail (AIP-009)
/// @notice v1: a deliberately small settlement splitter. One USDC payment per
///         order, atomically split between the manufacturer (seller of record)
///         and the DAO treasury (marketplace commission), with the store's
///         order commitment hash anchored on-chain.
/// @dev    See docs/INTERFACE.md for the frozen interface rationale.
contract ArrowSettlement is IArrowSettlement, Ownable2Step, Pausable {
    using SafeERC20 for IERC20;

    uint16 internal constant BPS_DENOMINATOR = 10_000;

    struct Manufacturer {
        address payout;
        bool active;
        uint16 minFeeBps;
        uint16 maxFeeBps;
    }

    /// @inheritdoc IArrowSettlement
    address public immutable usdc;

    /// @inheritdoc IArrowSettlement
    address public treasury;

    mapping(bytes32 manufacturerId => Manufacturer) internal _manufacturers;

    /// @inheritdoc IArrowSettlement
    mapping(bytes32 orderRef => bytes32 commitmentHash) public settledCommitment;

    constructor(address usdc_, address treasury_, address owner_) Ownable(owner_) {
        if (usdc_ == address(0) || treasury_ == address(0)) revert ZeroAddress();
        usdc = usdc_;
        treasury = treasury_;
        emit TreasurySet(treasury_);
    }

    // ----------------------------------------------------------------- views

    /// @inheritdoc IArrowSettlement
    function manufacturers(bytes32 manufacturerId)
        external
        view
        returns (address payout, bool active, uint16 minFeeBps, uint16 maxFeeBps)
    {
        Manufacturer storage m = _manufacturers[manufacturerId];
        return (m.payout, m.active, m.minFeeBps, m.maxFeeBps);
    }

    // ------------------------------------------------------------ settlement

    /// @inheritdoc IArrowSettlement
    function settle(
        bytes32 orderRef,
        bytes32 commitmentHash,
        bytes32 manufacturerId,
        uint256 amount,
        uint256 daoFee
    ) external whenNotPaused {
        if (amount == 0) revert ZeroAmount();
        if (commitmentHash == bytes32(0)) revert ZeroAmount();
        if (settledCommitment[orderRef] != bytes32(0)) revert AlreadySettled(orderRef);

        Manufacturer storage m = _manufacturers[manufacturerId];
        if (!m.active) revert UnknownOrInactiveManufacturer(manufacturerId);

        // Fee bounds: minFeeBps rounds down (a fee equal to the floor of the
        // bps computation is acceptable), maxFeeBps rounds up for the same
        // reason on the other side.
        uint256 minFee = (amount * m.minFeeBps) / BPS_DENOMINATOR;
        uint256 maxFee = (amount * m.maxFeeBps + BPS_DENOMINATOR - 1) / BPS_DENOMINATOR;
        if (daoFee < minFee || daoFee > maxFee || daoFee > amount) {
            revert FeeOutOfBounds(daoFee, amount);
        }

        settledCommitment[orderRef] = commitmentHash;

        IERC20 token = IERC20(usdc);
        token.safeTransferFrom(msg.sender, m.payout, amount - daoFee);
        if (daoFee > 0) {
            token.safeTransferFrom(msg.sender, treasury, daoFee);
        }

        emit OrderSettled(orderRef, manufacturerId, commitmentHash, msg.sender, amount, daoFee);
    }

    // --------------------------------------------------- owner (DAO multisig)

    /// @inheritdoc IArrowSettlement
    function setManufacturer(
        bytes32 manufacturerId,
        address payout,
        bool active,
        uint16 minFeeBps,
        uint16 maxFeeBps
    ) external onlyOwner {
        if (payout == address(0)) revert ZeroAddress();
        if (minFeeBps > maxFeeBps || maxFeeBps > BPS_DENOMINATOR) revert InvalidFeeBounds();
        _manufacturers[manufacturerId] =
            Manufacturer({payout: payout, active: active, minFeeBps: minFeeBps, maxFeeBps: maxFeeBps});
        emit ManufacturerSet(manufacturerId, payout, active, minFeeBps, maxFeeBps);
    }

    /// @inheritdoc IArrowSettlement
    function setTreasury(address newTreasury) external onlyOwner {
        if (newTreasury == address(0)) revert ZeroAddress();
        treasury = newTreasury;
        emit TreasurySet(newTreasury);
    }

    /// @inheritdoc IArrowSettlement
    function pause() external onlyOwner {
        _pause();
    }

    /// @inheritdoc IArrowSettlement
    function unpause() external onlyOwner {
        _unpause();
    }
}
