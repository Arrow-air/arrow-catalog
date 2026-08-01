// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {ArrowSettlement} from "../src/ArrowSettlement.sol";

/// @notice Deploys ArrowSettlement. All parameters come from the environment so
///         the same script serves anvil, Base Sepolia, and (eventually) mainnet:
///
///           USDC_ADDRESS      — canonical USDC token on the target chain
///           TREASURY_ADDRESS  — DAO treasury receiving the commission share
///           OWNER_ADDRESS     — contract owner (deployer on testnet; DAO
///                               multisig on mainnet via Ownable2Step transfer)
///
///         forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast
contract Deploy is Script {
    function run() external returns (ArrowSettlement settlement) {
        address usdc = vm.envAddress("USDC_ADDRESS");
        address treasury = vm.envAddress("TREASURY_ADDRESS");
        address owner = vm.envAddress("OWNER_ADDRESS");

        vm.startBroadcast();
        settlement = new ArrowSettlement(usdc, treasury, owner);
        vm.stopBroadcast();

        console2.log("ArrowSettlement:", address(settlement));
        console2.log("  usdc:    ", usdc);
        console2.log("  treasury:", treasury);
        console2.log("  owner:   ", owner);
    }
}
