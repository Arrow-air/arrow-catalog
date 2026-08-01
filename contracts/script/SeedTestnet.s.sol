// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {ArrowSettlement} from "../src/ArrowSettlement.sol";

/// @notice TESTNET ONLY. Registers the current catalog manufacturers on a
///         deployed ArrowSettlement so the store E2E flow has real registry
///         entries. Manufacturer ids follow the frozen convention:
///         keccak256(utf8(catalog manufacturer id)).
///
///           SETTLEMENT_ADDRESS     — deployed ArrowSettlement
///           THOMAS_TEXAS_PAYOUT    — payout wallet for catalog id "thomas-texas"
///           JULIUS_GERMANY_PAYOUT  — payout wallet for catalog id "julius-germany"
///
///         Fee bounds are seeded wide-but-sane (0.5%–25%): the catalog's
///         quiver-devkit offer carries a 20% daoFee, which must land inside
///         the bounds or settle() reverts FeeOutOfBounds. Production bounds
///         are an Erick/multisig decision. Mainnet registration is a
///         DAO-multisig action, not a script.
contract SeedTestnet is Script {
    uint16 internal constant MIN_FEE_BPS = 50;
    uint16 internal constant MAX_FEE_BPS = 2_500;

    function run() external {
        ArrowSettlement settlement = ArrowSettlement(vm.envAddress("SETTLEMENT_ADDRESS"));
        address thomasPayout = vm.envAddress("THOMAS_TEXAS_PAYOUT");
        address juliusPayout = vm.envAddress("JULIUS_GERMANY_PAYOUT");

        vm.startBroadcast();
        settlement.setManufacturer(
            keccak256("thomas-texas"), thomasPayout, true, MIN_FEE_BPS, MAX_FEE_BPS
        );
        settlement.setManufacturer(
            keccak256("julius-germany"), juliusPayout, true, MIN_FEE_BPS, MAX_FEE_BPS
        );
        vm.stopBroadcast();

        console2.log("Registered thomas-texas ->", thomasPayout);
        console2.log("Registered julius-germany ->", juliusPayout);
    }
}
