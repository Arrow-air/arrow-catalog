// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {ERC20} from "openzeppelin-contracts/contracts/token/ERC20/ERC20.sol";
import {ArrowSettlement} from "../src/ArrowSettlement.sol";

/// @dev 6-decimal mock so amounts match real USDC math. Local dev only.
contract DevUSDC is ERC20 {
    constructor() ERC20("Dev USDC", "USDC") {}

    function decimals() public pure override returns (uint8) {
        return 6;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

/// @notice LOCAL DEV ONLY. One-shot stack for driving the store against anvil:
///         deploys a mock 6-decimal USDC, deploys ArrowSettlement (deployer =
///         owner = treasury stand-in unless TREASURY_ADDRESS is set), registers
///         both catalog manufacturers to deterministic anvil accounts, and
///         mints the default anvil buyer 1M USDC.
///
///           anvil
///           forge script script/DevStack.s.sol \
///             --rpc-url http://127.0.0.1:8545 \
///             --private-key <anvil key 0> --broadcast
contract DevStack is Script {
    // Default anvil accounts 1..3 (account 0 is the deployer/owner).
    address internal constant TREASURY = 0x70997970C51812dc3A010C7d01b50e0d17dc79C8;
    address internal constant THOMAS_PAYOUT = 0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC;
    address internal constant JULIUS_PAYOUT = 0x90F79bf6EB2c4f870365E785982E1f101E93b906;

    function run() external {
        vm.startBroadcast();

        DevUSDC usdc = new DevUSDC();
        ArrowSettlement settlement =
            new ArrowSettlement(address(usdc), TREASURY, msg.sender);

        settlement.setManufacturer(
            keccak256("thomas-texas"), THOMAS_PAYOUT, true, 50, 2_500
        );
        settlement.setManufacturer(
            keccak256("julius-germany"), JULIUS_PAYOUT, true, 50, 2_500
        );

        usdc.mint(msg.sender, 1_000_000e6);

        vm.stopBroadcast();

        console2.log("DevUSDC:        ", address(usdc));
        console2.log("ArrowSettlement:", address(settlement));
        console2.log("treasury:       ", TREASURY);
        console2.log("thomas-texas payout:  ", THOMAS_PAYOUT);
        console2.log("julius-germany payout:", JULIUS_PAYOUT);
    }
}
