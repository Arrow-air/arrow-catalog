// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {ERC20} from "openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "openzeppelin-contracts/contracts/access/Ownable.sol";
import {Pausable} from "openzeppelin-contracts/contracts/utils/Pausable.sol";
import {ArrowSettlement} from "../src/ArrowSettlement.sol";
import {IArrowSettlement} from "../src/IArrowSettlement.sol";

contract MockUSDC is ERC20 {
    constructor() ERC20("USD Coin", "USDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract ArrowSettlementTest is Test {
    MockUSDC internal usdc;
    ArrowSettlement internal settlement;

    address internal constant MULTISIG = address(0xDA0);
    address internal constant TREASURY = address(0x7E5);
    address internal constant GARRISON_PAYOUT = address(0xA11CE);
    address internal constant BUYER = address(0xB0B);

    bytes32 internal constant MFR_GARRISON = keccak256("mfr_garrison_workshop");
    bytes32 internal constant ORDER_1 = keccak256("ord_2026_0001");
    bytes32 internal constant COMMIT_1 = keccak256("commitment-1");

    uint16 internal constant MIN_BPS = 300; // 3%
    uint16 internal constant MAX_BPS = 700; // 7%

    function setUp() public {
        usdc = new MockUSDC();
        settlement = new ArrowSettlement(address(usdc), TREASURY, MULTISIG);

        vm.prank(MULTISIG);
        settlement.setManufacturer(MFR_GARRISON, GARRISON_PAYOUT, true, MIN_BPS, MAX_BPS);

        usdc.mint(BUYER, 1_000_000e6);
        vm.prank(BUYER);
        usdc.approve(address(settlement), type(uint256).max);
    }

    // ------------------------------------------------------------ happy path

    function test_settle_splitsAndAnchors() public {
        uint256 amount = 10_000e6; // $10k devkit
        uint256 daoFee = 500e6; // 5%

        vm.expectEmit(true, true, false, true, address(settlement));
        emit IArrowSettlement.OrderSettled(ORDER_1, MFR_GARRISON, COMMIT_1, BUYER, amount, daoFee);

        vm.prank(BUYER);
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, amount, daoFee);

        assertEq(usdc.balanceOf(GARRISON_PAYOUT), amount - daoFee, "manufacturer share");
        assertEq(usdc.balanceOf(TREASURY), daoFee, "dao share");
        assertEq(usdc.balanceOf(address(settlement)), 0, "contract holds nothing");
        assertEq(settlement.settledCommitment(ORDER_1), COMMIT_1, "commitment anchored");
    }

    function test_settle_permissionless_anyPayer() public {
        address relayer = address(0xCC);
        usdc.mint(relayer, 1_000e6);
        vm.startPrank(relayer);
        usdc.approve(address(settlement), type(uint256).max);
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, 1_000e6, 50e6);
        vm.stopPrank();
        assertEq(settlement.settledCommitment(ORDER_1), COMMIT_1);
    }

    // ---------------------------------------------------------------- guards

    function test_settle_revert_replay() public {
        vm.startPrank(BUYER);
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, 1_000e6, 50e6);
        vm.expectRevert(abi.encodeWithSelector(IArrowSettlement.AlreadySettled.selector, ORDER_1));
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, 1_000e6, 50e6);
        vm.stopPrank();
    }

    function test_settle_revert_unknownManufacturer() public {
        bytes32 ghost = keccak256("mfr_ghost");
        vm.prank(BUYER);
        vm.expectRevert(
            abi.encodeWithSelector(IArrowSettlement.UnknownOrInactiveManufacturer.selector, ghost)
        );
        settlement.settle(ORDER_1, COMMIT_1, ghost, 1_000e6, 50e6);
    }

    function test_settle_revert_inactiveManufacturer() public {
        vm.prank(MULTISIG);
        settlement.setManufacturer(MFR_GARRISON, GARRISON_PAYOUT, false, MIN_BPS, MAX_BPS);
        vm.prank(BUYER);
        vm.expectRevert(
            abi.encodeWithSelector(
                IArrowSettlement.UnknownOrInactiveManufacturer.selector, MFR_GARRISON
            )
        );
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, 1_000e6, 50e6);
    }

    function test_settle_revert_feeTooLow() public {
        uint256 amount = 1_000e6;
        uint256 fee = (amount * MIN_BPS) / 10_000 - 1;
        vm.prank(BUYER);
        vm.expectRevert(
            abi.encodeWithSelector(IArrowSettlement.FeeOutOfBounds.selector, fee, amount)
        );
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, amount, fee);
    }

    function test_settle_revert_feeTooHigh() public {
        uint256 amount = 1_000e6;
        uint256 fee = (amount * MAX_BPS + 10_000 - 1) / 10_000 + 1;
        vm.prank(BUYER);
        vm.expectRevert(
            abi.encodeWithSelector(IArrowSettlement.FeeOutOfBounds.selector, fee, amount)
        );
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, amount, fee);
    }

    function test_settle_revert_zeroAmount() public {
        vm.prank(BUYER);
        vm.expectRevert(IArrowSettlement.ZeroAmount.selector);
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, 0, 0);
    }

    function test_settle_revert_zeroCommitment() public {
        vm.prank(BUYER);
        vm.expectRevert(IArrowSettlement.ZeroAmount.selector);
        settlement.settle(ORDER_1, bytes32(0), MFR_GARRISON, 1_000e6, 50e6);
    }

    function test_settle_revert_whenPaused() public {
        vm.prank(MULTISIG);
        settlement.pause();
        vm.prank(BUYER);
        vm.expectRevert(Pausable.EnforcedPause.selector);
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, 1_000e6, 50e6);
    }

    function test_settle_worksAfterUnpause() public {
        vm.startPrank(MULTISIG);
        settlement.pause();
        settlement.unpause();
        vm.stopPrank();
        vm.prank(BUYER);
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, 1_000e6, 50e6);
    }

    function test_settle_insufficientAllowanceReverts() public {
        address stranger = address(0x51);
        usdc.mint(stranger, 1_000e6);
        vm.prank(stranger); // no approval
        vm.expectRevert();
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, 1_000e6, 50e6);
        // failed settle must not mark the order settled
        assertEq(settlement.settledCommitment(ORDER_1), bytes32(0));
    }

    // ------------------------------------------------------------- ownership

    function test_setManufacturer_onlyOwner() public {
        vm.prank(BUYER);
        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, BUYER));
        settlement.setManufacturer(MFR_GARRISON, BUYER, true, 0, 0);
    }

    function test_setManufacturer_revert_invalidBounds() public {
        vm.startPrank(MULTISIG);
        vm.expectRevert(IArrowSettlement.InvalidFeeBounds.selector);
        settlement.setManufacturer(MFR_GARRISON, GARRISON_PAYOUT, true, 500, 300);
        vm.expectRevert(IArrowSettlement.InvalidFeeBounds.selector);
        settlement.setManufacturer(MFR_GARRISON, GARRISON_PAYOUT, true, 0, 10_001);
        vm.stopPrank();
    }

    function test_setTreasury() public {
        address newTreasury = address(0x7E6);
        vm.prank(MULTISIG);
        settlement.setTreasury(newTreasury);
        assertEq(settlement.treasury(), newTreasury);

        vm.prank(BUYER);
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, 1_000e6, 50e6);
        assertEq(usdc.balanceOf(newTreasury), 50e6);
    }

    function test_setTreasury_revert_zero() public {
        vm.prank(MULTISIG);
        vm.expectRevert(IArrowSettlement.ZeroAddress.selector);
        settlement.setTreasury(address(0));
    }

    function test_constructor_revert_zeroAddresses() public {
        vm.expectRevert(IArrowSettlement.ZeroAddress.selector);
        new ArrowSettlement(address(0), TREASURY, MULTISIG);
        vm.expectRevert(IArrowSettlement.ZeroAddress.selector);
        new ArrowSettlement(address(usdc), address(0), MULTISIG);
    }

    function test_ownership_isTwoStep() public {
        vm.prank(MULTISIG);
        settlement.transferOwnership(BUYER);
        assertEq(settlement.owner(), MULTISIG, "owner unchanged until accepted");
        vm.prank(BUYER);
        settlement.acceptOwnership();
        assertEq(settlement.owner(), BUYER);
    }

    // ------------------------------------------------------------------ fuzz

    /// Conservation: manufacturer share + dao share == amount, contract keeps 0.
    function testFuzz_settle_conservation(uint96 amountRaw, uint16 feeBps) public {
        uint256 amount = bound(uint256(amountRaw), 1, 1_000_000e6);
        feeBps = uint16(bound(feeBps, MIN_BPS, MAX_BPS));
        uint256 daoFee = (amount * feeBps) / 10_000;

        vm.prank(BUYER);
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, amount, daoFee);

        assertEq(usdc.balanceOf(GARRISON_PAYOUT) + usdc.balanceOf(TREASURY), amount);
        assertEq(usdc.balanceOf(address(settlement)), 0);
    }

    /// Any daoFee outside [floor(min), ceil(max)] must revert.
    function testFuzz_settle_feeBounds(uint96 amountRaw, uint256 daoFee) public {
        uint256 amount = bound(uint256(amountRaw), 1, 1_000_000e6);
        daoFee = bound(daoFee, 0, amount * 2);

        uint256 minFee = (amount * MIN_BPS) / 10_000;
        uint256 maxFee = (amount * MAX_BPS + 10_000 - 1) / 10_000;
        bool inBounds = daoFee >= minFee && daoFee <= maxFee && daoFee <= amount;

        vm.prank(BUYER);
        if (!inBounds) {
            vm.expectRevert(
                abi.encodeWithSelector(IArrowSettlement.FeeOutOfBounds.selector, daoFee, amount)
            );
        }
        settlement.settle(ORDER_1, COMMIT_1, MFR_GARRISON, amount, daoFee);
    }
}
